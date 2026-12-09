import type { Metadata } from "next";

import LegalDocument from "@/components/LegalDocument";

export const metadata: Metadata = {
  title: "隐私政策 | MapPlanPro"
};

export default function PrivacyPolicyPage() {
  return (
    <LegalDocument
      eyebrow="MapPlanPro / Privacy Policy"
      title="「进京了吗」隐私政策"
      meta="生效日期：2026年12月9日 · 最近更新：2026年12月9日"
    >
      <p className="legal-highlight">
        本页面为待确认草稿：【请填写：开发者名称】与【请填写：联系邮箱】需要替换为真实信息后才能对外发布。
      </p>

      <p>
        【请填写：开发者名称】（以下简称“我们”）是「进京了吗」iOS
        应用（以下简称“本应用”）的开发者。我们非常重视您的隐私。本隐私政策说明本应用如何收集、使用、存储和保护您的信息，以及您享有的权利。
        请在使用本应用前仔细阅读。
      </p>

      <section>
        <h2>一、我们收集和使用的信息</h2>
        <p>本应用没有账号系统，不要求注册或登录。为了提供路线规划与摄像头避让功能，我们会处理以下信息：</p>
        <div className="legal-table-wrap">
          <table>
            <thead>
              <tr>
                <th>信息类型</th>
                <th>使用目的</th>
                <th>是否离开设备</th>
              </tr>
            </thead>
            <tbody>
              <tr>
                <td>地理位置（仅使用期间）</td>
                <td>将当前位置设为路线起点，并在地图上显示您的位置</td>
                <td>用于路线规划时，起点和终点坐标会通过高德地图 SDK 发送给高德服务器</td>
              </tr>
              <tr>
                <td>搜索关键词</td>
                <td>搜索起点、终点和避让地点</td>
                <td>发送给高德服务器以返回搜索结果</td>
              </tr>
              <tr>
                <td>摄像头点位数据</td>
                <td>在地图上显示摄像头，并用于路线避让计算</td>
                <td>仅从我们的服务器下载到本地，不会上传</td>
              </tr>
              <tr>
                <td>购买与订阅状态</td>
                <td>判断会员权益是否生效</td>
                <td>由 App Store 返回，我们不接收您的支付账号、卡号等信息</td>
              </tr>
              <tr>
                <td>使用偏好</td>
                <td>保存避让半径、安全模式、导航选项和最近搜索的地点（最多 10 条）</td>
                <td>仅保存在本机，不会上传</td>
              </tr>
            </tbody>
          </table>
        </div>
      </section>

      <section>
        <h2>二、我们申请的系统权限</h2>
        <div className="legal-table-wrap">
          <table>
            <thead>
              <tr>
                <th>权限</th>
                <th>用途</th>
                <th>关闭方式</th>
              </tr>
            </thead>
            <tbody>
              <tr>
                <td>位置信息（使用期间）</td>
                <td>设置路线起点并在地图上定位</td>
                <td>可随时在系统“设置”中关闭；关闭后仍可手动搜索起点</td>
              </tr>
            </tbody>
          </table>
        </div>
        <p>本应用不申请通讯录、相册、相机、麦克风、通讯记录等权限，也不在后台获取您的位置。</p>
      </section>

      <section>
        <h2>三、第三方服务</h2>
        <div className="legal-table-wrap">
          <table>
            <thead>
              <tr>
                <th>名称</th>
                <th>提供方</th>
                <th>使用目的</th>
                <th>隐私政策</th>
              </tr>
            </thead>
            <tbody>
              <tr>
                <td>高德地图 iOS SDK（地图、搜索、定位）</td>
                <td>高德软件有限公司</td>
                <td>地图显示、地点搜索、驾车路线规划</td>
                <td>
                  <a href="https://lbs.amap.com/" target="_blank" rel="noopener noreferrer">
                    高德开放平台
                  </a>
                </td>
              </tr>
              <tr>
                <td>Apple StoreKit</td>
                <td>Apple</td>
                <td>应用内购买、订阅与免费试用</td>
                <td>
                  <a href="https://www.apple.com/legal/privacy/" target="_blank" rel="noopener noreferrer">
                    Apple 隐私政策
                  </a>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <p>
          第三方 SDK 会按照其自身的隐私政策处理必要的信息。当您使用“高德导航”跳转时，路线的起点、终点和途经点会交给高德地图应用，这部分信息受高德地图的隐私政策约束。
        </p>
      </section>

      <section>
        <h2>四、信息的存储</h2>
        <ul>
          <li>您的位置不会存储，仅在地图上实时使用。</li>
          <li>使用偏好和最近搜索的地点仅保存在您的设备本地，卸载本应用即被删除。</li>
          <li>订阅状态缓存在本机，并在每次打开应用时与 App Store 核对。</li>
        </ul>
      </section>

      <section>
        <h2>五、您的权利</h2>
        <ul>
          <li>您可以在系统设置中随时关闭位置权限。</li>
          <li>您可以在系统“设置 › Apple ID › 订阅”中管理或取消订阅。</li>
          <li>由于我们不保存您的个人信息，卸载本应用即可删除本地数据。</li>
          <li>如对隐私有疑问，可通过【请填写：联系邮箱】联系我们。</li>
        </ul>
      </section>

      <section>
        <h2>六、未成年人保护</h2>
        <p>本应用面向驾驶人，不面向不满 14 周岁的儿童。如果我们发现在未获得同意的情况下收集了儿童信息，会尽快删除。</p>
      </section>

      <section>
        <h2>七、本政策的更新</h2>
        <p>我们可能因功能变化更新本政策，并在本页面公布。政策更新后，页面顶部的生效日期会相应调整。</p>
      </section>

      <section>
        <h2>八、联系我们</h2>
        <p>
          开发者：【请填写：开发者名称】
          <br />
          联系邮箱：【请填写：联系邮箱】
        </p>
      </section>
    </LegalDocument>
  );
}
