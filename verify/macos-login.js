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
        const bars = process().menuBars()
        const extras = bars.find(bar => bar.attributes.byName('AXRole').value() === 'AXExtrasMenuBar')
        const items = (extras || bars[bars.length - 1]).menuBarItems()
        return items[0]
    })
    button.click()
    try {
        return waitFor('GoldBar menu', () => {
            // Depending on the AppKit version a tracking menu is exposed on the
            // menu bar item or directly on the accessory process.
            for (const parent of [button, process()]) {
                for (const menu of parent.menus()) {
                    if (menu.menuItems.byName('登录时启动').exists()) return menu
                }
            }
        })
    } catch (error) {
        const bars = process().menuBars().map(bar => [bar.role(), bar.menuBarItems().map(item =>
            [item.name(), item.description(), item.menus().map(menu => menu.menuItems.name())])])
        throw new Error(error.message + ' AX bars: ' + JSON.stringify(bars) +
            '; windows: ' + process().windows.name() + '; menus: ' + process().menus().map(menu => menu.menuItems.name()))
    }
}

function checked(menu) {
    return Boolean(menu.menuItems.byName('登录时启动').attributes.byName('AXMenuItemMarkChar').value())
}

function selectItem(menu, title) {
    const item = menu.menuItems.byName(title)
    item.click()
    waitFor(title + ' to close menu', () => !item.exists())
}

function verifyState(menu, expected, step, allowPending = false) {
    const labels = menu.menuItems.name()
    const pending = labels.some(label => label && label.includes('待批准'))
    if (allowPending && pending) return
    if (checked(menu) !== expected) {
        throw new Error(step + ': unexpected login checkmark. Expected ' + expected + ', items: ' + menu.menuItems.name())
    }
    if (pending) {
        throw new Error('Approval required in this test account')
    }
    const error = menu.menuItems.name().find(label => label && label.includes('设置失败'))
    if (error) throw new Error(error)
}

function run() {
    let menu = openMenu()
    verifyState(menu, false, 'first launch')
    selectItem(menu, '登录时启动')
    menu = openMenu()
    verifyState(menu, true, 'enable')
    selectItem(menu, '退出')
    waitFor('quit', () => !process().exists())
    runner.doShellScript('open /Applications/GoldBar.app')
    menu = openMenu()
    verifyState(menu, true, 'relaunch')
    selectItem(menu, '登录时启动')
    menu = openMenu()
    verifyState(menu, false, 'disable')
    selectItem(menu, '登录时启动')
    // Remove the installed app through the OS login-items interface while GoldBar is running.
    const entry = waitFor('system login item', () => se.loginItems().find(item => item.path() === '/Applications/GoldBar.app'))
    se.delete(entry)
    menu = openMenu()
    verifyState(menu, false, 'external removal', true)
    selectItem(menu, '退出')
    waitFor('quit', () => !process().exists())
    return 'Verified default, enable, relaunch, disable, and external removal.'
}
