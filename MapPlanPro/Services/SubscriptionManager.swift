import Foundation
import StoreKit

extension Notification.Name {
    static let subscriptionStatusDidChange = Notification.Name("MapPlanPro.subscriptionStatusDidChange")
}

enum SubscriptionPlan: String, CaseIterable {
    case yearly = "com.mapPlan.MapPlanPro.pro.yearly"
    case monthly = "com.mapPlan.MapPlanPro.pro.monthly"
    case lifetime = "com.mapPlan.MapPlanPro.pro.lifetime"

    var title: String {
        switch self {
        case .yearly:
            return "连续包年 Pro"
        case .monthly:
            return "连续包月 Pro"
        case .lifetime:
            return "永久买断 Pro"
        }
    }

    var fallbackPriceText: String {
        switch self {
        case .yearly:
            return "¥98"
        case .monthly:
            return "¥18"
        case .lifetime:
            return "¥198"
        }
    }

    var periodUnitText: String {
        switch self {
        case .yearly:
            return "/年"
        case .monthly:
            return "/月"
        case .lifetime:
            return " 买断"
        }
    }

    var defaultFreeTrialDays: Int? {
        switch self {
        case .yearly:
            return 3
        case .monthly, .lifetime:
            return nil
        }
    }

    func subtitle(isEligibleForFreeTrial: Bool, trialDays: Int?) -> String {
        switch self {
        case .yearly:
            if isEligibleForFreeTrial, let days = trialDays, days > 0 {
                return "前 \(days) 天免费试用 · 之后折合 ¥8.1/月"
            }
            return "折合 ¥8.1/月 · 全年畅享自动避让"
        case .monthly:
            return "按月灵活订阅 · 随时可取消"
        case .lifetime:
            return "一次付费 · 永久尊享全部避让权益"
        }
    }

    func badgeText(isEligibleForFreeTrial: Bool, trialDays: Int?) -> String? {
        switch self {
        case .yearly:
            if isEligibleForFreeTrial, let days = trialDays, days > 0 {
                return "免费试用 \(days) 天 · 省 55%"
            }
            return "最受欢迎 · 省 55%"
        case .monthly:
            return nil
        case .lifetime:
            return "终身有效"
        }
    }
}

enum SubscriptionError: LocalizedError {
    case productUnavailable
    case verificationFailed
    case userCancelled
    case pendingTransaction

    var errorDescription: String? {
        switch self {
        case .productUnavailable:
            return "暂时无法获取商品信息，请检查网络或稍后重试。"
        case .verificationFailed:
            return "订单签名校验失败，请稍后重试。"
        case .userCancelled:
            return "已取消购买。"
        case .pendingTransaction:
            return "交易正在等待家长批准或系统确认。"
        }
    }
}

@MainActor
final class SubscriptionManager {
    static let shared = SubscriptionManager()

    static let dailyFreeAutoAvoidanceLimit = 1

    private enum StorageKey {
        static let cachedProStatus = "subscription.cachedProStatus"
        static let cachedActivePlanID = "subscription.cachedActivePlanID"
        static let cachedIsInFreeTrial = "subscription.cachedIsInFreeTrial"
        static let cachedExpirationTimestamp = "subscription.cachedExpirationTimestamp"
        static let hasEverSubscribedOrTrialed = "subscription.hasEverSubscribedOrTrialed"
        static let freeUsageDate = "subscription.freeAutoAvoidanceDate"
        static let freeUsageCount = "subscription.freeAutoAvoidanceCount"
    }

    private(set) var productsByID: [String: Product] = [:]
    private(set) var freeTrialEligibilityByPlan: [SubscriptionPlan: Bool] = [:]
    private(set) var freeTrialDaysByPlan: [SubscriptionPlan: Int] = [:]
    // The StoreKit-backed status. `isProSubscribed` also honours the Debug-only override.
    private var cachedProStatus: Bool
    private(set) var isInFreeTrialPeriod: Bool
    private(set) var activePlan: SubscriptionPlan?
    private(set) var expirationDate: Date?
    private var updatesTask: Task<Void, Never>?

    /// Effective Pro status: a real StoreKit entitlement, or the Debug-only override.
    var isProSubscribed: Bool {
        debugProOverrideActive || cachedProStatus
    }

    private init() {
        cachedProStatus = UserDefaults.standard.bool(forKey: StorageKey.cachedProStatus)
        isInFreeTrialPeriod = UserDefaults.standard.bool(forKey: StorageKey.cachedIsInFreeTrial)
        if let rawPlanID = UserDefaults.standard.string(forKey: StorageKey.cachedActivePlanID) {
            activePlan = SubscriptionPlan(rawValue: rawPlanID)
        } else {
            activePlan = nil
        }

        let savedExpiration = UserDefaults.standard.double(forKey: StorageKey.cachedExpirationTimestamp)
        if savedExpiration > 0 {
            expirationDate = Date(timeIntervalSince1970: savedExpiration)
        } else {
            expirationDate = nil
        }

        let hasUsedBefore = UserDefaults.standard.bool(forKey: StorageKey.hasEverSubscribedOrTrialed)
        for plan in SubscriptionPlan.allCases {
            if let defaultDays = plan.defaultFreeTrialDays {
                freeTrialDaysByPlan[plan] = defaultDays
                freeTrialEligibilityByPlan[plan] = !isProSubscribed && !hasUsedBefore
            } else {
                freeTrialEligibilityByPlan[plan] = false
            }
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    // MARK: - Debug Overrides (Debug builds only)

    #if DEBUG
    private static let debugProOverrideKey = "subscription.debugProOverride"

    /// Debug 构建专用：开启后所有权益判断都按 Pro 会员处理，不扣免费额度、不触发付费墙。
    /// 这段代码不会编进 Release 构建。
    var debugProOverrideEnabled: Bool {
        get {
            UserDefaults.standard.bool(forKey: Self.debugProOverrideKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.debugProOverrideKey)
            NotificationCenter.default.post(name: .subscriptionStatusDidChange, object: self)
        }
    }

    /// Debug 构建专用：把今天的免费自动避让次数清零，用于测试额度用尽后的付费墙触发。
    func debugResetDailyFreeQuota() {
        UserDefaults.standard.removeObject(forKey: StorageKey.freeUsageDate)
        UserDefaults.standard.removeObject(forKey: StorageKey.freeUsageCount)
        NotificationCenter.default.post(name: .subscriptionStatusDidChange, object: self)
    }

    /// Debug 构建专用：清掉本地缓存的订阅状态，再从 StoreKit 重新读取。
    func debugResetSubscriptionState() async {
        let cachedKeys = [
            StorageKey.cachedProStatus,
            StorageKey.cachedActivePlanID,
            StorageKey.cachedIsInFreeTrial,
            StorageKey.cachedExpirationTimestamp,
            StorageKey.hasEverSubscribedOrTrialed
        ]
        for key in cachedKeys {
            UserDefaults.standard.removeObject(forKey: key)
        }
        cachedProStatus = false
        isInFreeTrialPeriod = false
        activePlan = nil
        expirationDate = nil
        NotificationCenter.default.post(name: .subscriptionStatusDidChange, object: self)
        await refreshEntitlements()
        await loadProducts()
    }
    #endif

    private var debugProOverrideActive: Bool {
        #if DEBUG
        return debugProOverrideEnabled
        #else
        return false
        #endif
    }

    // MARK: - Lifecycle & Entitlement Observation

    func startObservingTransactions() {
        guard updatesTask == nil else { return }

        updatesTask = Task { [weak self] in
            await self?.refreshEntitlements()
            await self?.loadProducts()

            for await verificationResult in Transaction.updates {
                guard let self else { return }
                await self.handle(transactionResult: verificationResult)
            }
        }
    }

    // MARK: - Free Trial Queries

    func isEligibleForFreeTrial(for plan: SubscriptionPlan) -> Bool {
        if isProSubscribed {
            return false
        }
        return freeTrialEligibilityByPlan[plan] ?? false
    }

    func freeTrialDays(for plan: SubscriptionPlan) -> Int? {
        guard isEligibleForFreeTrial(for: plan) else {
            return nil
        }
        return freeTrialDaysByPlan[plan] ?? plan.defaultFreeTrialDays
    }

    var firstFreeTrialEligiblePlan: SubscriptionPlan? {
        for plan in SubscriptionPlan.allCases {
            if isEligibleForFreeTrial(for: plan) {
                return plan
            }
        }
        return nil
    }

    // MARK: - Feature Gate & Daily Free Quota

    var canPerformAutomaticAvoidance: Bool {
        if isProSubscribed {
            return true
        }
        return remainingFreeAutoAvoidanceCount > 0
    }

    var remainingFreeAutoAvoidanceCount: Int {
        let usedCount = todayUsedFreeAutoAvoidanceCount()
        return max(0, Self.dailyFreeAutoAvoidanceLimit - usedCount)
    }

    func consumeFreeAutoAvoidanceIfNeeded() {
        guard !isProSubscribed else { return }
        let todayKey = Self.todayDateString()
        let currentCount = todayUsedFreeAutoAvoidanceCount()
        UserDefaults.standard.set(todayKey, forKey: StorageKey.freeUsageDate)
        UserDefaults.standard.set(currentCount + 1, forKey: StorageKey.freeUsageCount)
        NotificationCenter.default.post(name: .subscriptionStatusDidChange, object: self)
    }

    var membershipSummaryText: String {
        if debugProOverrideActive {
            return "调试模式 · 已模拟 Pro 会员（仅 Debug 构建）"
        }
        if isProSubscribed {
            if isInFreeTrialPeriod {
                if let exp = expirationDate {
                    let dateText = Self.shortDateFormatter.string(from: exp)
                    return "3 天免费试用中 · 有效期至 \(dateText)"
                }
                return "3 天免费试用中 · 尊享全部 Pro 权益"
            }
            if let plan = activePlan {
                if plan == .lifetime {
                    return "已开通永久买断 Pro 会员"
                }
                if let exp = expirationDate {
                    let dateText = Self.shortDateFormatter.string(from: exp)
                    return "已开通 \(plan.title) · 至 \(dateText)"
                }
                return "已开通 \(plan.title)"
            }
            return "已开通 Pro 会员"
        }

        let remaining = remainingFreeAutoAvoidanceCount
        if firstFreeTrialEligiblePlan != nil {
            return "免费版 · 可开启 3 天免费试用（今日余 \(remaining) 次限免）"
        }
        return "免费版 · 今日剩余 \(remaining) 次免费自动避让"
    }

    // MARK: - StoreKit 2 Operations

    func loadProducts() async {
        let productIDs = SubscriptionPlan.allCases.map(\.rawValue)
        do {
            let storeProducts = try await Product.products(for: productIDs)
            var mapping: [String: Product] = [:]
            var updatedEligibility: [SubscriptionPlan: Bool] = [:]
            var updatedTrialDays: [SubscriptionPlan: Int] = [:]

            for product in storeProducts {
                mapping[product.id] = product
                guard let plan = SubscriptionPlan(rawValue: product.id) else {
                    continue
                }
                if let subscription = product.subscription,
                   let introOffer = subscription.introductoryOffer,
                   introOffer.paymentMode == .freeTrial {
                    let isEligible = await subscription.isEligibleForIntroOffer
                    updatedEligibility[plan] = isEligible
                    updatedTrialDays[plan] = Self.daysCount(from: introOffer.period)
                } else {
                    updatedEligibility[plan] = false
                }
            }

            productsByID = mapping
            for (plan, eligible) in updatedEligibility {
                freeTrialEligibilityByPlan[plan] = eligible
            }
            for (plan, days) in updatedTrialDays {
                freeTrialDaysByPlan[plan] = days
            }
            NotificationCenter.default.post(name: .subscriptionStatusDidChange, object: self)
        } catch {
            // Keep fallback metadata when StoreKit products cannot be fetched offline
        }
    }

    func displayPrice(for plan: SubscriptionPlan) -> String {
        if let product = productsByID[plan.rawValue] {
            return product.displayPrice
        }
        return plan.fallbackPriceText
    }

    func purchase(plan: SubscriptionPlan) async throws {
        if productsByID[plan.rawValue] == nil {
            await loadProducts()
        }
        guard let product = productsByID[plan.rawValue] else {
            throw SubscriptionError.productUnavailable
        }

        let result = try await product.purchase()
        switch result {
        case .success(let verificationResult):
            let transaction = try verify(verificationResult)
            await transaction.finish()
            await refreshEntitlements()
            await loadProducts()

        case .userCancelled:
            throw SubscriptionError.userCancelled

        case .pending:
            throw SubscriptionError.pendingTransaction

        @unknown default:
            throw SubscriptionError.productUnavailable
        }
    }

    func restorePurchases() async throws {
        try await AppStore.sync()
        await refreshEntitlements()
        await loadProducts()
    }

    func refreshEntitlements() async {
        var foundActivePlan: SubscriptionPlan?
        var latestExpiration: Date?
        var foundFreeTrial = false
        var hadAnySubscriptionHistory = UserDefaults.standard.bool(forKey: StorageKey.hasEverSubscribedOrTrialed)

        for await verificationResult in Transaction.currentEntitlements {
            guard let transaction = try? verify(verificationResult) else {
                continue
            }
            hadAnySubscriptionHistory = true

            guard transaction.revocationDate == nil else {
                continue
            }
            if let expiration = transaction.expirationDate, expiration < Date() {
                continue
            }

            let isIntroTrial = (transaction.offerType == .introductory)

            if let matchedPlan = SubscriptionPlan(rawValue: transaction.productID) {
                if matchedPlan == .lifetime {
                    foundActivePlan = .lifetime
                    latestExpiration = nil
                    foundFreeTrial = false
                    break
                } else if foundActivePlan != .yearly {
                    foundActivePlan = matchedPlan
                    latestExpiration = transaction.expirationDate
                    foundFreeTrial = isIntroTrial
                }
            }
        }

        let newStatus = (foundActivePlan != nil)
        cachedProStatus = newStatus
        isInFreeTrialPeriod = newStatus && foundFreeTrial
        activePlan = foundActivePlan
        expirationDate = latestExpiration

        if newStatus || hadAnySubscriptionHistory {
            UserDefaults.standard.set(true, forKey: StorageKey.hasEverSubscribedOrTrialed)
            for plan in SubscriptionPlan.allCases {
                freeTrialEligibilityByPlan[plan] = false
            }
        }

        UserDefaults.standard.set(newStatus, forKey: StorageKey.cachedProStatus)
        UserDefaults.standard.set(isInFreeTrialPeriod, forKey: StorageKey.cachedIsInFreeTrial)
        UserDefaults.standard.set(foundActivePlan?.rawValue, forKey: StorageKey.cachedActivePlanID)
        if let exp = latestExpiration {
            UserDefaults.standard.set(exp.timeIntervalSince1970, forKey: StorageKey.cachedExpirationTimestamp)
        } else {
            UserDefaults.standard.removeObject(forKey: StorageKey.cachedExpirationTimestamp)
        }

        NotificationCenter.default.post(name: .subscriptionStatusDidChange, object: self)
    }

    // MARK: - Private Helpers

    private func handle(transactionResult: VerificationResult<Transaction>) async {
        guard let transaction = try? verify(transactionResult) else {
            return
        }
        await transaction.finish()
        await refreshEntitlements()
        await loadProducts()
    }

    private func verify<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            throw SubscriptionError.verificationFailed
        case .verified(let safeValue):
            return safeValue
        }
    }

    private static func daysCount(from period: Product.SubscriptionPeriod) -> Int {
        switch period.unit {
        case .day:
            return period.value
        case .week:
            return period.value * 7
        case .month:
            return period.value * 30
        case .year:
            return period.value * 365
        @unknown default:
            return 3
        }
    }

    private func todayUsedFreeAutoAvoidanceCount() -> Int {
        let savedDate = UserDefaults.standard.string(forKey: StorageKey.freeUsageDate)
        let todayKey = Self.todayDateString()
        guard savedDate == todayKey else {
            return 0
        }
        return UserDefaults.standard.integer(forKey: StorageKey.freeUsageCount)
    }

    private static func todayDateString() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}
