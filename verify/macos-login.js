// Run with osascript -l JavaScript in the disposable macOS runner's GUI session.
const se = Application('System Events')
const runner = Application.currentApplication()
runner.includeStandardAdditions = true

function waitFor(description, probe) {
    let lastError = ''
    for (let i = 0; i < 40; i++) {
        try {
            const value = probe()
            if (value) return value
        } catch (error) { lastError = error.message }
        delay(0.25)
    }
    throw new Error(description + ' timed out. ' + lastError)
}

function process() {
    return se.applicationProcesses.whose({bundleIdentifier: 'local.goldbar'})[0]
}

function openMenu() {
    const button = waitFor('GoldBar menu bar item', () => {
        for (const bar of process().menuBars()) {
            const items = bar.menuBarItems()
            if (items.length) return items[0]
        }
    })
    button.click()
    return waitFor('GoldBar menu', () => {
        const menu = button.menus[0]
        if (menu.menuItems.byName('登录时启动').exists()) return menu
    })
}

function checked(menu) {
    return Boolean(menu.menuItems.byName('登录时启动').attributes.byName('AXMenuItemMarkChar').value())
}

function verifyState(menu, expected) {
    if (checked(menu) !== expected) {
        throw new Error('Unexpected login checkmark. Expected ' + expected + ', items: ' + menu.menuItems.name())
    }
    if (menu.menuItems.name().some(label => label && label.includes('待批准'))) {
        throw new Error('Approval required in this test account')
    }
    const error = menu.menuItems.name().find(label => label && label.includes('设置失败'))
    if (error) throw new Error(error)
}

function run() {
    let menu = openMenu()
    verifyState(menu, false)
    menu.menuItems.byName('登录时启动').click()
    menu = openMenu()
    verifyState(menu, true)
    menu.menuItems.byName('退出').click()
    waitFor('quit', () => !process().exists())
    runner.doShellScript('open /Applications/GoldBar.app')
    menu = openMenu()
    verifyState(menu, true)
    menu.menuItems.byName('登录时启动').click()
    menu = openMenu()
    verifyState(menu, false)
    menu.menuItems.byName('登录时启动').click()
    // Remove the installed app through the OS login-items interface while GoldBar is running.
    const entry = waitFor('system login item', () => se.loginItems().find(item => item.path() === '/Applications/GoldBar.app'))
    se.delete(entry)
    menu = openMenu()
    verifyState(menu, false)
    menu.menuItems.byName('退出').click()
    waitFor('quit', () => !process().exists())
    return 'Verified default, enable, relaunch, disable, and external removal.'
}
