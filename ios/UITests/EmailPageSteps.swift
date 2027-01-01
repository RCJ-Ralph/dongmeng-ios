import XCTest

/// 邮箱页上的几步（验证码的新页面，2027-01-01 打开），几份测试共用。对的验证码是假服务器认的那一个，不联网。
extension XCTestCase {
    private func waitOnEmailPage(_ app: XCUIApplication, _ name: String, _ isDone: () -> Bool) {
        let end = Date().addingTimeInterval(20)
        while Date() < end {
            if isDone() { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        let tree = XCTAttachment(string: app.debugDescription)
        (tree.name, tree.lifetime) = ("tree-\(name)", .keepAlways)
        add(tree)
        XCTFail("等不到：\(name)")
    }

    /// 登录页能点了：点「通过邮箱继续」，等填邮箱那屏能打字。
    func openEmailPage(_ app: XCUIApplication) {
        app.buttons["通过邮箱继续"].tap()
        let box = app.textFields["邮箱"]
        XCTAssertTrue(box.waitForExistence(timeout: 10), "进了填邮箱那屏")
        waitOnEmailPage(app, "邮箱框能点") { box.isHittable }
    }

    /// 停在填邮箱那屏、邮箱已经有了：发验证码，填对的那一个，填满自动交。
    func signInByCode(_ app: XCUIApplication) {
        let send = app.buttons["发送验证码"], code = app.textFields["signup.code"]
        waitOnEmailPage(app, "「发送验证码」能点") { send.isEnabled && send.isHittable }
        send.tap()
        waitOnEmailPage(app, "六格能填") { code.exists && code.isHittable }
        // 换屏还没停稳时先不打字。
        Thread.sleep(forTimeInterval: 0.6)
        code.typeText("481926")
    }

    /// 停在填邮箱那屏：点「用密码登录」，等两格都能填。
    func openPasswordPage(_ app: XCUIApplication) -> (name: XCUIElement, password: XCUIElement) {
        let open = app.buttons["用密码登录"]
        waitOnEmailPage(app, "「用密码登录」能点") { open.isHittable }
        open.tap()
        let name = app.textFields["邮箱或用户名"], password = app.secureTextFields["signup.password"]
        XCTAssertTrue(name.waitForExistence(timeout: 10), "到用密码登录那屏")
        waitOnEmailPage(app, "两格能填") { name.isHittable && password.isHittable }
        return (name, password)
    }
}
