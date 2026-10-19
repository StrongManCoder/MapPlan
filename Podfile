platform :ios, '15.0'

target 'MapPlanPro' do
  use_frameworks! :linkage => :static

  # AMap3DMap brings MAMapKit and its AMapFoundationKit dependency.
  pod 'AMap3DMap'
  # AMapSearch provides AMapSearchKit for geocoding and route planning.
  pod 'AMapSearch'
  # SQLite-backed persistence for imported camera data.
  pod 'GRDB.swift', '~> 6.24'

  pod 'SnapKit', '~> 5.7.1'
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
    end
  end

  # CocoaPods resource scripts create files inside Pods during the build.
  # Xcode's user script sandbox blocks that generated file by default.
  installer.aggregate_targets.each do |aggregate_target|
    aggregate_target.user_project.native_targets.each do |target|
      target.build_configurations.each do |config|
        config.build_settings['ENABLE_USER_SCRIPT_SANDBOXING'] = 'NO'
      end
    end
  end
end


