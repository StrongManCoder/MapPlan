# 高德地图 iOS 避让点路径规划

## 工程入口

使用 CocoaPods 安装依赖后，必须打开：

```text
MapPlanPro.xcworkspace
```

不要直接打开 `MapPlanPro.xcodeproj`，否则 CocoaPods 依赖不会作为工程依赖参与构建。

当前 Pod：

```ruby
pod 'AMap3DMap'
pod 'AMapSearch'
pod 'GRDB.swift', '~> 6.24'
```

对应版本由 `Podfile.lock` 锁定。地图和搜索 SDK 使用高德官方 Pod，摄像头数据使用 GRDB 保存到本地 SQLite。

## 高德 SDK

工程使用：

```text
MAMapKit       地图显示、标注、圆形覆盖物、路线折线
AMapSearchKit  POI 搜索和驾车路径规划
AMapFoundationKit
CoreLocation   系统定位
```

启动时在 `AppDelegate` 配置隐私状态和 Key：

```swift
MAMapView.updatePrivacyShow(.didShow, privacyInfo: .didContain)
MAMapView.updatePrivacyAgree(.didAgree)
AMapSearchAPI.updatePrivacyShow(.didShow, privacyInfo: .didContain)
AMapSearchAPI.updatePrivacyAgree(.didAgree)
AMapServices.shared().apiKey = key
```

Key 位于 `MapPlanPro/Info.plist` 的 `AMapAPIKey`。提交代码到公共仓库前，应改为不包含真实 Key 的配置方案，并在高德控制台限制 Bundle ID 和使用范围。

## 路线规划

路线服务封装在：

```text
MapPlanPro/Services/DrivingRoutePlanningService.swift
MapPlanPro/Services/AMapDrivingRouteService.swift
```

驾车请求使用高德路径规划 2.0：

```swift
let request = AMapDrivingCalRouteSearchRequest()
request.origin = AMapGeoPoint.location(
    withLatitude: CGFloat(origin.latitude),
    longitude: CGFloat(origin.longitude)
)
request.destination = AMapGeoPoint.location(
    withLatitude: CGFloat(destination.latitude),
    longitude: CGFloat(destination.longitude)
)
request.strategy = 32
request.avoidpolygons = polygons
searchAPI.aMapDrivingV2RouteSearch(request)
```

当前默认策略 `32` 为高德推荐策略。服务将高德返回的 `AMapRoute`、`AMapPath`、`AMapStep` 转为应用层的 `DrivingRouteResult`，首页只依赖应用层协议。

注意坐标顺序：

```text
CLLocationCoordinate2D(latitude: 纬度, longitude: 经度)
AMapGeoPoint.location(withLatitude: 纬度, longitude: 经度)
```

而 Web Service 的字符串通常是：

```text
经度,纬度
```

## 避让点

避让点模型位于：

```text
MapPlanPro/Models/AvoidPoint.swift
```

每个避让点由“坐标 + 半径”组成。避让页面支持：

```text
5m / 10m / 20m / 30m / 50m / 100m
```

首页最多提交 32 个启用避让点。`AvoidPolygonBuilder` 将一个点按米转换为 8 个顶点的近似圆形，再生成 `AMapGeoPolygon`。地图上使用 `MACircle` 展示相同半径。

高德路径规划 2.0 的避让区域约束需要在产品层遵守：

```text
最多 32 个避让区域
每个区域最多 16 个顶点
单个区域面积不能超过 81 平方公里
```

起点或终点进入避让半径时，首页会在请求前阻止规划并提示用户调整位置。

## 起终点搜索

首页的起点和终点都支持：

1. 输入关键词调用 `AMapPOIKeywordsSearchRequest`
2. 展示地点列表
3. 选择地点写入坐标
4. 点击地图直接选点
5. 交换起点和终点
6. 使用当前位置作为默认起点

首页右下角定位按钮只负责将地图中心移动到当前位置。起点是否跟随当前位置由 `originUsesCurrentLocation` 控制；用户搜索或地图选点后会停止自动更新起点。

## 摄像头数据录入

摄像头入口位于首页导航栏右侧，页面实现为：

```text
MapPlanPro/CameraImportViewController.swift
MapPlanPro/Services/CameraJSONImporter.swift
MapPlanPro/Services/CameraDatabase.swift
MapPlanPro/Models/CameraPosition.swift
```

页面流程：

```text
粘贴 JSON
  -> 解析预览
  -> 查看有效/重复/无效数量
  -> 批量写入 SQLite
  -> 查看和删除已保存数据
```

支持两种顶层格式：

```json
[
  {
    "id": "camera-001",
    "name": "示例摄像头",
    "longitude": 116.4074,
    "latitude": 39.9042
  }
]
```

```json
{
  "data": [
    {
      "externalId": "camera-001",
      "name": "示例摄像头",
      "lng": "116.4074",
      "lat": "39.9042"
    }
  ]
}
```

解析器会兼容 `longitude/latitude`、`lng/lat`、`lon/lat`，并检查经度范围 `-180...180`、纬度范围 `-90...90`。

去重优先级：

```text
id
externalId + 坐标
name + 坐标
```

导入在一个 SQLite 事务中完成。数据库文件位于应用沙盒的：

```text
Library/Application Support/camera_positions.sqlite
```

## 测试清单

建议在真机或已安装运行时的 Simulator 中验证：

- 首页起点默认显示“我所在的位置”
- 定位授权后当前位置能写入起点
- 起点和终点搜索结果可以选择
- 交换按钮能交换坐标和输入框文本
- 地图点击能设置起点、终点和避让点
- 六种避让半径显示正确
- 第 33 个避让点无法添加
- 路线 Polyline 能绘制并自动缩放
- 起点或终点落入避让区时会阻止请求
- 同一份摄像头 JSON 重复导入不会新增记录
- JSON 中的无效坐标会被统计
- 左滑删除和清空数据库有效
- 无网络、超时和无路线结果有可理解提示

命令行可执行的源码检查：

```bash
swiftc -parse MapPlanPro/*.swift \
  MapPlanPro/Geometry/*.swift \
  MapPlanPro/Models/*.swift \
  MapPlanPro/Services/*.swift
```

实际运行时请使用 Xcode 打开 workspace，并在高德控制台配置与当前 Bundle ID 匹配的 iOS Key。
