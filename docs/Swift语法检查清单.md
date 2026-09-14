# Swift 语法检查清单

每次编辑 Swift 文件后，提交或交付前按以下顺序检查。

## 基础检查

- [ ] 使用 `swiftc -parse` 检查项目 Swift 源文件是否能通过语法解析。
- [ ] 使用 `git diff --check` 检查空白字符和补丁格式问题。
- [ ] 在 Xcode 中执行一次实际 Build，确认模块、SDK 和 CocoaPods 依赖可以正常编译。
- [ ] 检查本次修改涉及的 API 是否匹配当前 SDK 版本，尤其关注 Xcode 的 renamed/deprecated 提示。

推荐命令：

```bash
swiftc -parse MapPlanPro/*.swift \
  MapPlanPro/Geometry/*.swift \
  MapPlanPro/Models/*.swift \
  MapPlanPro/Services/*.swift

git diff --check
```

## 类型推断歧义检查

- [ ] 对可选值使用 `map`、`flatMap`、`compactMap`、三目表达式或多层可选链时，确认闭包输入和返回值类型明确。
- [ ] 不要把可选值的 `map` 和字符串插值、赋值目标的可选类型混在一行中，避免出现 `Type of expression is ambiguous without a type annotation`。
- [ ] 如果表达式同时包含 `Optional`、字符串插值和 UIKit 属性赋值，优先拆成局部变量或使用 `if let` / `guard let`。
- [ ] 对复杂集合转换，在闭包参数或结果处添加明确类型，例如：
  `let value: String = items.map { item -> String in ... }`
- [ ] 修复类型推断错误后，重新执行完整的 `swiftc -parse`，不要只检查当前文件。

### 已记录案例

错误：

```text
Type of expression is ambiguous without a type annotation
```

触发代码：

```swift
cell.detailTextLabel?.text =
    searchResultSource?.title.map { "\($0) · \(result.address)" }
```

问题原因：

- `searchResultSource?.title` 处于可选链上下文。
- `map` 闭包又包含字符串插值和 UIKit 可选属性赋值。
- 编译器无法在整条表达式中稳定推断最终的可选层级和闭包结果类型。

推荐写法：

```swift
if let sourceTitle = searchResultSource?.title {
    cell.detailTextLabel?.text = "\(sourceTitle) · \(result.address)"
} else {
    cell.detailTextLabel?.text = result.address
}
```

也可以先明确中间变量类型：

```swift
let sourceTitle: String? = searchResultSource?.title
let detailText: String = sourceTitle.map {
    "\($0) · \(result.address)"
} ?? result.address
cell.detailTextLabel?.text = detailText
```

## 编辑后的快速复核

- [ ] 搜索本次修改附近的 `?.map {`、`?.flatMap {`、`?.compactMap {`。
- [ ] 搜索多行三目表达式、嵌套字符串插值和复杂链式调用。
- [ ] 对发现的复杂表达式优先拆分，不为了追求一行代码而牺牲类型清晰度。
- [ ] 确认新增的 `String`、`Bool`、数字和 UIKit 属性赋值没有隐式混用。
