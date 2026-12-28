import SwiftUI
import LiveTransCore

private struct PlanTableKey: EnvironmentKey { static let defaultValue = PlanTable.builtIn }

extension EnvironmentValues {
    /// 各方案的数字和换算，`LiveTransApp` 从 `AppModel.planTable` 放进来。
    var planTable: PlanTable {
        get { self[PlanTableKey.self] }
        set { self[PlanTableKey.self] = newValue }
    }

    /// 秒换成 Credits。页面都用它换，服务器改了数就一起变。
    var creditRate: CreditRate { planTable.rate }
}
