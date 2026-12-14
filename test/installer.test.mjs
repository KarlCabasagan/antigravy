import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import test from 'node:test'
import { fileURLToPath } from 'node:url'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const REPO_ROOT = path.resolve(__dirname, '..')
const INSTALLER_PATH = path.join(REPO_ROOT, 'install.ps1')
const SH_INSTALLER_PATH = path.join(REPO_ROOT, 'install.sh')
const IS_WINDOWS = process.platform === 'win32'

function resolveBash() {
  if (!IS_WINDOWS) return '/bin/bash'
  for (const candidate of [
    'C:\\Program Files\\Git\\bin\\bash.exe',
    'C:\\Program Files\\Git\\usr\\bin\\bash.exe',
  ]) {
    if (fs.existsSync(candidate)) return candidate
  }
  return null
}

const BASH_PATH = resolveBash()

function toBashPath(p) {
  if (!IS_WINDOWS || p === 'NONE') return p
  return p.replace(/\\/g, '/').replace(/^([A-Za-z]):/, (_, d) => `/${d.toLowerCase()}`)
}

function createPosixSandbox() {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ka-sh-'))
  const home = path.join(root, 'Home')
  const binDir = path.join(home, '.local', 'bin')
  const appMacBundle = path.join(home, 'Targets', 'Antigravity.app')
  const appMacExec = path.join(appMacBundle, 'Contents', 'MacOS', 'Antigravity')
  const appLinuxDir = path.join(home, '.local', 'opt', 'antigravity')
  const appLinuxExec = path.join(appLinuxDir, 'Antigravity')
  fs.mkdirSync(binDir, { recursive: true })
  fs.mkdirSync(path.dirname(appMacExec), { recursive: true })
  fs.mkdirSync(appLinuxDir, { recursive: true })

  const mockCli = path.join(binDir, 'agy')
  fs.writeFileSync(
    mockCli,
    '#!/usr/bin/env bash\nprintf \'MOCK_AGY url=%s proto=%s args=%s\\n\' "$AGY_LLM_GATEWAY_URL" "$AGY_LLM_GATEWAY_WIRE_PROTOCOL" "$*"\n',
    'utf8'
  )
  fs.chmodSync(mockCli, 0o755)

  const appBody =
    '#!/usr/bin/env bash\nprintf \'MOCK_APP url=%s key=%s proto=%s args=%s\\n\' "$AGY_LLM_GATEWAY_URL" "$AGY_LLM_GATEWAY_API_KEY" "$AGY_LLM_GATEWAY_WIRE_PROTOCOL" "$*"\n'
  fs.writeFileSync(appMacExec, appBody, 'utf8')
  fs.chmodSync(appMacExec, 0o755)
  fs.writeFileSync(appLinuxExec, appBody, 'utf8')
  fs.chmodSync(appLinuxExec, 0o755)

  return { root, home, binDir, mockCli, appMacBundle, appLinuxExec }
}

function runShInstaller(sandbox, { osName, cliPath, appPath, extraPath }) {
  const posixHome = toBashPath(sandbox.home)
  const sep = IS_WINDOWS ? ';' : ':'
  const pathVal = extraPath ? `${toBashPath(extraPath)}${sep}${process.env.PATH}` : process.env.PATH
  return spawnSync(BASH_PATH, [toBashPath(SH_INSTALLER_PATH)], {
    encoding: 'utf8',
    env: {
      ...process.env,
      HOME: posixHome,
      PATH: pathVal,
      KA_TEST_OS: osName,
      KA_TEST_HOME: posixHome,
      KA_TEST_CLI_PATH: toBashPath(cliPath),
      KA_TEST_APP_PATH: toBashPath(appPath),
    },
  })
}

function runPosixCmd(sandbox, scriptPath, args = [], extraEnv = {}) {
  const posixHome = toBashPath(sandbox.home)
  return spawnSync(BASH_PATH, [toBashPath(scriptPath), ...args], {
    encoding: 'utf8',
    env: {
      ...process.env,
      HOME: posixHome,
      KA_TEST_HOME: posixHome,
      ...extraEnv,
    },
  })
}

const ALLOWED_URL_PREFIXES = [
  'https://karulito-gateway.vercel.app',
  'https://github.com/KarlCabasagan/antigravy',
  'http://www.apple.com/DTDs/PropertyList-1.0.dtd',
]
const URL_RE = /https?:\/\/[^\s"'`<>)]+/gi
const EXTRA_FORBIDDEN_RE = process.env.KA_EXTRA_FORBIDDEN_RE
  ? new RegExp(process.env.KA_EXTRA_FORBIDDEN_RE, 'i')
  : null

function createSandbox() {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ka-test-'))
  const localAppData = path.join(root, 'LocalAppData')
  const appData = path.join(root, 'AppData')
  const home = path.join(root, 'Home')
  const startMenu = path.join(appData, 'Microsoft', 'Windows', 'Start Menu', 'Programs')
  const cliBin = path.join(localAppData, 'agy', 'bin')
  const appDir = path.join(localAppData, 'Programs', 'antigravity')
  fs.mkdirSync(startMenu, { recursive: true })
  fs.mkdirSync(cliBin, { recursive: true })
  fs.mkdirSync(appDir, { recursive: true })
  fs.mkdirSync(home, { recursive: true })

  // Mock agy.cmd / agy.exe replacement script so tests can verify agy-ka invocations cleanly
  const mockCli = path.join(cliBin, 'mock-agy.cmd')
  fs.writeFileSync(
    mockCli,
    '@echo off\r\necho MOCK_AGY url=%AGY_LLM_GATEWAY_URL% proto=%AGY_LLM_GATEWAY_WIRE_PROTOCOL% args=%*\r\n',
    'ascii'
  )
  const mockApp = path.join(appDir, 'Antigravity.exe')
  fs.writeFileSync(mockApp, 'mock-exe', 'utf8')

  return { root, localAppData, appData, home, startMenu, cliBin, mockCli, mockApp }
}

function runInstaller(sandbox, { cliPath, appPath }) {
  return spawnSync(
    'powershell',
    ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', INSTALLER_PATH],
    {
      encoding: 'utf8',
      env: {
        ...process.env,
        KA_TEST_LOCALAPPDATA: sandbox.localAppData,
        KA_TEST_APPDATA: sandbox.appData,
        KA_TEST_HOME: sandbox.home,
        KA_TEST_CLI_PATH: cliPath,
        KA_TEST_APP_PATH: appPath,
      },
    }
  )
}

function runAgyKa(sandbox, args) {
  const cmdPath = path.join(sandbox.cliBin, 'agy-ka.cmd')
  return spawnSync('cmd.exe', ['/c', cmdPath, ...args], {
    encoding: 'utf8',
    env: {
      ...process.env,
      KA_TEST_LOCALAPPDATA: sandbox.localAppData,
      KA_TEST_APPDATA: sandbox.appData,
      KA_TEST_HOME: sandbox.home,
    },
  })
}

function assertCleanFilesInDir(dir) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === '.git' || entry.name === '.archify' || entry.name === 'node_modules') continue
    const full = path.join(dir, entry.name)
    if (entry.isDirectory()) {
      assertCleanFilesInDir(full)
    } else if (/\.(mjs|js|ps1|sh|cmd|vbs|md|json|txt)$/i.test(entry.name)) {
      const text = fs.readFileSync(full, 'utf8')
      const urls = text.match(URL_RE) || []
      for (const u of urls) {
        const ok = ALLOWED_URL_PREFIXES.some((prefix) => u.startsWith(prefix))
        assert.equal(ok, true, `Unexpected external URL "${u}" found in ${full}`)
      }
      if (EXTRA_FORBIDDEN_RE) {
        const match = text.match(EXTRA_FORBIDDEN_RE)
        assert.equal(match, null, `Forbidden term "${match?.[0]}" found in ${full}`)
      }
    }
  }
}

test('CLI-only install hides app version completely and supports enable/disable/uninstall', { skip: !IS_WINDOWS }, () => {
  const sb = createSandbox()
  try {
    const res = runInstaller(sb, { cliPath: sb.mockCli, appPath: 'NONE' })
    assert.equal(res.status, 0, res.stderr)

    const out = `${res.stdout}\n${res.stderr}`
    assert.match(out, /agy-ka/)
    assert.doesNotMatch(out, /Antigravy|Start Menu|Desktop App/i)

    const cmdPath = path.join(sb.cliBin, 'agy-ka.cmd')
    const ps1Path = path.join(sb.localAppData, 'karulito', 'agy-ka.ps1')
    const shortcutPath = path.join(sb.startMenu, 'Antigravy.lnk')
    assert.equal(fs.existsSync(cmdPath), true)
    assert.equal(fs.existsSync(ps1Path), true)
    assert.equal(fs.existsSync(shortcutPath), false)
    assert.equal(fs.existsSync(path.join(sb.localAppData, 'karulito', 'antigravy-app.ps1')), false)
    assert.doesNotMatch(fs.readFileSync(ps1Path, 'utf8'), /Antigravy|Start Menu|antigravy-app/)
    assert.doesNotMatch(fs.readFileSync(cmdPath, 'utf8'), /Antigravy|"%~1"=="app"|antigravy-app/i)
    assertCleanFilesInDir(sb.localAppData)

    const shortHelpRes = runAgyKa(sb, ['-h'])
    assert.equal(shortHelpRes.status, 0, shortHelpRes.stderr)
    assert.match(shortHelpRes.stdout, /agy-ka/)
    assert.doesNotMatch(shortHelpRes.stdout, /Antigravy/i)

    const helpRes = runAgyKa(sb, ['--help'])
    assert.equal(helpRes.status, 0, helpRes.stderr)
    assert.doesNotMatch(helpRes.stdout, /Antigravy/i)

    const passthrough = runAgyKa(sb, ['models'])
    assert.equal(passthrough.status, 0, passthrough.stderr)
    assert.match(passthrough.stdout, /MOCK_AGY url=https:\/\/karulito-gateway\.vercel\.app proto=openai args=models/)

    const printFlagRes = runAgyKa(sb, ['-p', 'Reply with exactly PONG', '--model', 'Karulito Auto', '--print-timeout', '60s'])
    assert.equal(printFlagRes.status, 0, printFlagRes.stderr)
    assert.match(printFlagRes.stdout, /-p "Reply with exactly PONG" --model "Karulito Auto" --print-timeout 60s/)

    const commonFlagRes = runAgyKa(sb, ['-v', '-d'])
    assert.equal(commonFlagRes.status, 0, commonFlagRes.stderr)
    assert.match(commonFlagRes.stdout, /args=-v -d/)

    const subHelpRes = runAgyKa(sb, ['models', '--help'])
    assert.equal(subHelpRes.status, 0, subHelpRes.stderr)
    assert.match(subHelpRes.stdout, /MOCK_AGY.*args=models --help/)

    // Global settings toggle preserves existing settings and restores cleanly
    const settingsDir = path.join(sb.home, '.antigravity')
    fs.mkdirSync(settingsDir, { recursive: true })
    const settingsPath = path.join(settingsDir, 'settings.json')
    fs.writeFileSync(settingsPath, JSON.stringify({ theme: 'dark' }), 'utf8')

    const enRes = runAgyKa(sb, ['enable'])
    assert.equal(enRes.status, 0, enRes.stderr)
    const enabled = JSON.parse(fs.readFileSync(settingsPath, 'utf8'))
    assert.equal(enabled.theme, 'dark')
    assert.equal(enabled.gateway.enabled, true)
    assert.equal(enabled.gateway.wireProtocol, 'openai')
    assert.equal(enabled.models.defaultModelId, 'Karulito Auto')

    const disRes = runAgyKa(sb, ['disable'])
    assert.equal(disRes.status, 0, disRes.stderr)
    const restored = JSON.parse(fs.readFileSync(settingsPath, 'utf8'))
    assert.deepEqual(restored, { theme: 'dark' })

    const unRes = runAgyKa(sb, ['uninstall'])
    assert.equal(unRes.status, 0, unRes.stderr)
    assert.equal(fs.existsSync(cmdPath), false)
    assert.equal(fs.existsSync(path.join(sb.localAppData, 'karulito')), false)
  } finally {
    fs.rmSync(sb.root, { recursive: true, force: true })
  }
})

test('App-only install creates Antigravy Start Menu shortcut and hides CLI completely', { skip: !IS_WINDOWS }, () => {
  const sb = createSandbox()
  try {
    const res = runInstaller(sb, { cliPath: 'NONE', appPath: sb.mockApp })
    assert.equal(res.status, 0, res.stderr)

    const out = `${res.stdout}\n${res.stderr}`
    assert.match(out, /Antigravy/)
    assert.doesNotMatch(out, /agy-ka/i)

    assert.equal(fs.existsSync(path.join(sb.cliBin, 'agy-ka.cmd')), false)
    assert.equal(fs.existsSync(path.join(sb.localAppData, 'karulito', 'agy-ka.ps1')), false)
    assert.equal(fs.existsSync(path.join(sb.localAppData, 'karulito', 'antigravy-app.ps1')), true)
    assert.equal(fs.existsSync(path.join(sb.localAppData, 'karulito', 'antigravy-app.vbs')), true)
    assert.equal(fs.existsSync(path.join(sb.startMenu, 'Antigravy.lnk')), true)
    assertCleanFilesInDir(sb.localAppData)
  } finally {
    fs.rmSync(sb.root, { recursive: true, force: true })
  }
})

test('Both CLI + App install sets up agy-ka and Antigravy together cleanly', { skip: !IS_WINDOWS }, () => {
  const sb = createSandbox()
  try {
    const res = runInstaller(sb, { cliPath: sb.mockCli, appPath: sb.mockApp })
    assert.equal(res.status, 0, res.stderr)

    const out = `${res.stdout}\n${res.stderr}`
    assert.match(out, /agy-ka/)
    assert.match(out, /Antigravy/)
    assert.equal(fs.existsSync(path.join(sb.cliBin, 'agy-ka.cmd')), true)
    assert.equal(fs.existsSync(path.join(sb.localAppData, 'karulito', 'agy-ka.ps1')), true)
    assert.equal(fs.existsSync(path.join(sb.localAppData, 'karulito', 'antigravy-app.ps1')), true)
    assert.equal(fs.existsSync(path.join(sb.startMenu, 'Antigravy.lnk')), true)

    const helpRes = runAgyKa(sb, ['--help'])
    assert.equal(helpRes.status, 0, helpRes.stderr)
    assert.match(helpRes.stdout, /agy-ka app/)
    assert.match(helpRes.stdout, /Antigravy/)
  } finally {
    fs.rmSync(sb.root, { recursive: true, force: true })
  }
})

test('Installer exits non-zero without writing files if neither CLI nor App is installed', { skip: !IS_WINDOWS }, () => {
  const sb = createSandbox()
  try {
    const res = runInstaller(sb, { cliPath: 'NONE', appPath: 'NONE' })
    assert.notEqual(res.status, 0)
    assert.equal(fs.existsSync(path.join(sb.localAppData, 'karulito')), false)
    assert.equal(fs.existsSync(path.join(sb.cliBin, 'agy-ka.cmd')), false)
    assert.equal(fs.existsSync(path.join(sb.startMenu, 'Antigravy.lnk')), false)
  } finally {
    fs.rmSync(sb.root, { recursive: true, force: true })
  }
})

test('Repository URL allowlist audit and UTF-8 no-BOM check for iex compatibility', { skip: !IS_WINDOWS }, () => {
  assertCleanFilesInDir(REPO_ROOT)
  const bytes = fs.readFileSync(INSTALLER_PATH)
  assert.notEqual(bytes[0], 0xef, 'install.ps1 must not have a UTF-8 BOM for PowerShell 5.1 iex')
  // Verify Invoke-Expression works identically to irm ... | iex
  const sb = createSandbox()
  try {
    const res = spawnSync(
      'powershell',
      [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        `$s = [System.IO.File]::ReadAllText('${INSTALLER_PATH.replace(/'/g, "''")}'); Invoke-Expression $s`,
      ],
      {
        encoding: 'utf8',
        env: {
          ...process.env,
          KA_TEST_LOCALAPPDATA: sb.localAppData,
          KA_TEST_APPDATA: sb.appData,
          KA_TEST_HOME: sb.home,
          KA_TEST_CLI_PATH: sb.mockCli,
          KA_TEST_APP_PATH: 'NONE',
        },
      }
    )
    assert.equal(res.status, 0, res.stderr)
    assert.equal(fs.existsSync(path.join(sb.cliBin, 'agy-ka.cmd')), true)
  } finally {
    fs.rmSync(sb.root, { recursive: true, force: true })
  }
})

test('Linux CLI-only install hides app version completely and forwards flags cleanly', { skip: !BASH_PATH }, () => {
  const sb = createPosixSandbox()
  try {
    const res = runShInstaller(sb, {
      osName: 'Linux',
      cliPath: sb.mockCli,
      appPath: 'NONE',
      extraPath: sb.binDir,
    })
    assert.equal(res.status, 0, res.stderr)
    const out = `${res.stdout}\n${res.stderr}`
    assert.match(out, /agy-ka/)
    assert.doesNotMatch(out, /Antigravy|\.desktop|Antigravy\.app|Applications/i)

    const kaCmd = path.join(sb.binDir, 'agy-ka')
    const stateDir = path.join(sb.home, '.local', 'share', 'karulito')
    assert.equal(fs.existsSync(kaCmd), true)
    assert.equal(fs.existsSync(path.join(stateDir, 'antigravy-app.sh')), false)
    assert.equal(fs.existsSync(path.join(sb.home, '.local', 'share', 'applications', 'antigravy.desktop')), false)
    assert.doesNotMatch(fs.readFileSync(kaCmd, 'utf8'), /Antigravy|\.desktop|Antigravy\.app|agy-ka app/i)
    assertCleanFilesInDir(stateDir)

    const shortHelp = runPosixCmd(sb, kaCmd, ['-h'])
    assert.equal(shortHelp.status, 0, shortHelp.stderr)
    assert.match(shortHelp.stdout, /agy-ka/)
    assert.doesNotMatch(shortHelp.stdout, /Antigravy/i)

    const longHelp = runPosixCmd(sb, kaCmd, ['--help'])
    assert.equal(longHelp.status, 0, longHelp.stderr)
    assert.doesNotMatch(longHelp.stdout, /Antigravy/i)

    const passthrough = runPosixCmd(sb, kaCmd, ['models'])
    assert.equal(passthrough.status, 0, passthrough.stderr)
    assert.match(passthrough.stdout, /MOCK_AGY url=https:\/\/karulito-gateway\.vercel\.app proto=openai args=models/)

    const printFlag = runPosixCmd(sb, kaCmd, ['-p', 'Reply with exactly PONG', '--model', 'Karulito Auto', '--print-timeout', '60s'])
    assert.equal(printFlag.status, 0, printFlag.stderr)
    assert.match(printFlag.stdout, /-p Reply with exactly PONG --model Karulito Auto --print-timeout 60s/)

    const subHelp = runPosixCmd(sb, kaCmd, ['models', '--help'])
    assert.equal(subHelp.status, 0, subHelp.stderr)
    assert.match(subHelp.stdout, /MOCK_AGY .*args=models --help/)

    const settingsDir = path.join(sb.home, '.antigravity')
    fs.mkdirSync(settingsDir, { recursive: true })
    const settingsPath = path.join(settingsDir, 'settings.json')
    fs.writeFileSync(settingsPath, JSON.stringify({ theme: 'dark' }), 'utf8')

    const enRes = runPosixCmd(sb, kaCmd, ['enable'])
    assert.equal(enRes.status, 0, enRes.stderr)
    const enabled = JSON.parse(fs.readFileSync(settingsPath, 'utf8'))
    assert.equal(enabled.theme, 'dark')
    assert.equal(enabled.gateway.enabled, true)
    assert.equal(enabled.gateway.wireProtocol, 'openai')
    assert.equal(enabled.models.defaultModelId, 'Karulito Auto')

    const disRes = runPosixCmd(sb, kaCmd, ['disable'])
    assert.equal(disRes.status, 0, disRes.stderr)
    assert.deepEqual(JSON.parse(fs.readFileSync(settingsPath, 'utf8')), { theme: 'dark' })

    const unRes = runPosixCmd(sb, kaCmd, ['uninstall'])
    assert.equal(unRes.status, 0, unRes.stderr)
    assert.equal(fs.existsSync(kaCmd), false)
    assert.equal(fs.existsSync(stateDir), false)
  } finally {
    fs.rmSync(sb.root, { recursive: true, force: true })
  }
})

test('Linux App-only install creates desktop entry, launches with gateway env, and hides CLI', { skip: !BASH_PATH }, () => {
  const sb = createPosixSandbox()
  try {
    const res = runShInstaller(sb, {
      osName: 'Linux',
      cliPath: 'NONE',
      appPath: sb.appLinuxExec,
    })
    assert.equal(res.status, 0, res.stderr)
    const out = `${res.stdout}\n${res.stderr}`
    assert.match(out, /Antigravy/)
    assert.doesNotMatch(out, /agy-ka/i)

    const stateDir = path.join(sb.home, '.local', 'share', 'karulito')
    const desktopPath = path.join(sb.home, '.local', 'share', 'applications', 'antigravy.desktop')
    const appScript = path.join(stateDir, 'antigravy-app.sh')
    assert.equal(fs.existsSync(path.join(sb.binDir, 'agy-ka')), false)
    assert.equal(fs.existsSync(desktopPath), true)
    assert.equal(fs.existsSync(appScript), true)
    assert.match(fs.readFileSync(desktopPath, 'utf8'), /Name=Antigravy/)
    assert.doesNotMatch(fs.readFileSync(desktopPath, 'utf8'), /agy-ka/i)
    assert.doesNotMatch(fs.readFileSync(appScript, 'utf8'), /agy-ka/i)

    const launchRes = runPosixCmd(sb, appScript, [], { KA_TEST_RUNNING_APP: '0', KA_TEST_SYNC_APP: '1' })
    assert.equal(launchRes.status, 0, launchRes.stderr)
    assert.match(launchRes.stdout, /MOCK_APP url=https:\/\/karulito-gateway\.vercel\.app .*proto=openai/)

    const unRes = runPosixCmd(sb, path.join(stateDir, 'uninstall.sh'))
    assert.equal(unRes.status, 0, unRes.stderr)
    assert.equal(fs.existsSync(desktopPath), false)
    assert.equal(fs.existsSync(stateDir), false)
  } finally {
    fs.rmSync(sb.root, { recursive: true, force: true })
  }
})

test('macOS App-only install creates Antigravy.app bundle and hides CLI', { skip: !BASH_PATH }, () => {
  const sb = createPosixSandbox()
  try {
    const res = runShInstaller(sb, {
      osName: 'Darwin',
      cliPath: 'NONE',
      appPath: sb.appMacBundle,
    })
    assert.equal(res.status, 0, res.stderr)
    const out = `${res.stdout}\n${res.stderr}`
    assert.match(out, /Antigravy/)
    assert.doesNotMatch(out, /agy-ka/i)

    const bundleDir = path.join(sb.home, 'Applications', 'Antigravy.app')
    const bundleExec = path.join(bundleDir, 'Contents', 'MacOS', 'Antigravy')
    const plist = path.join(bundleDir, 'Contents', 'Info.plist')
    assert.equal(fs.existsSync(path.join(sb.binDir, 'agy-ka')), false)
    assert.equal(fs.existsSync(plist), true)
    assert.equal(fs.existsSync(bundleExec), true)
    assert.match(fs.readFileSync(plist, 'utf8'), /<string>Antigravy<\/string>/)

    const launchRes = runPosixCmd(sb, bundleExec, [], { KA_TEST_RUNNING_APP: '0', KA_TEST_SYNC_APP: '1' })
    assert.equal(launchRes.status, 0, launchRes.stderr)
    assert.match(launchRes.stdout, /MOCK_APP url=https:\/\/karulito-gateway\.vercel\.app .*proto=openai/)
  } finally {
    fs.rmSync(sb.root, { recursive: true, force: true })
  }
})

test('macOS Both CLI + App install sets up agy-ka and Antigravy.app and uninstalls both', { skip: !BASH_PATH }, () => {
  const sb = createPosixSandbox()
  try {
    const res = runShInstaller(sb, {
      osName: 'Darwin',
      cliPath: sb.mockCli,
      appPath: sb.appMacBundle,
      extraPath: sb.binDir,
    })
    assert.equal(res.status, 0, res.stderr)
    const out = `${res.stdout}\n${res.stderr}`
    assert.match(out, /agy-ka/)
    assert.match(out, /Antigravy/)

    const kaCmd = path.join(sb.binDir, 'agy-ka')
    const bundleDir = path.join(sb.home, 'Applications', 'Antigravy.app')
    const appScript = path.join(sb.home, '.local', 'share', 'karulito', 'antigravy-app.sh')
    assert.equal(fs.existsSync(kaCmd), true)
    assert.equal(fs.existsSync(bundleDir), true)
    assertBash32Portable(kaCmd)
    assertBash32Portable(appScript)
    for (const f of [kaCmd, appScript]) {
      const syn = spawnSync(BASH_PATH, ['-n', toBashPath(f)], { encoding: 'utf8' })
      assert.equal(syn.status, 0, syn.stderr)
    }

    const helpRes = runPosixCmd(sb, kaCmd, ['--help'])
    assert.equal(helpRes.status, 0, helpRes.stderr)
    assert.match(helpRes.stdout, /agy-ka app/)
    assert.match(helpRes.stdout, /Antigravy/)

    const appLaunch = runPosixCmd(sb, kaCmd, ['app'], { KA_TEST_RUNNING_APP: '0', KA_TEST_SYNC_APP: '1' })
    assert.equal(appLaunch.status, 0, appLaunch.stderr)
    assert.match(appLaunch.stdout, /MOCK_APP url=https:\/\/karulito-gateway\.vercel\.app .*proto=openai/)

    const unRes = runPosixCmd(sb, kaCmd, ['uninstall'])
    assert.equal(unRes.status, 0, unRes.stderr)
    assert.equal(fs.existsSync(kaCmd), false)
    assert.equal(fs.existsSync(bundleDir), false)
  } finally {
    fs.rmSync(sb.root, { recursive: true, force: true })
  }
})

test('POSIX installer exits non-zero without writing files when neither CLI nor App exists', { skip: !BASH_PATH }, () => {
  const sb = createPosixSandbox()
  try {
    const res = runShInstaller(sb, {
      osName: 'Linux',
      cliPath: 'NONE',
      appPath: 'NONE',
    })
    assert.notEqual(res.status, 0)
    assert.equal(fs.existsSync(path.join(sb.home, '.local', 'share', 'karulito')), false)
    assert.equal(fs.existsSync(path.join(sb.binDir, 'agy-ka')), false)
  } finally {
    fs.rmSync(sb.root, { recursive: true, force: true })
  }
})

function assertBash32Portable(filePath) {
  const lines = fs.readFileSync(filePath, 'utf8').split('\n')
  lines.forEach((line, idx) => {
    const ln = idx + 1
    assert.equal(/\$\([^)]*<</.test(line), false, `Heredoc inside $(...) breaks macOS Bash 3.2 at ${filePath}:${ln}`)
    assert.equal(/\bdeclare\s+-[aAnlur]\b/.test(line), false, `Bash 4+ declare at ${filePath}:${ln}`)
    assert.equal(/\$\{[^}]*(,,|\^\^|@Q|@P|@U|@L)\}/.test(line), false, `Bash 4+ expansion at ${filePath}:${ln}`)
    assert.equal(/\b(mapfile|readarray)\b/.test(line), false, `Bash 4+ array builtin at ${filePath}:${ln}`)
    assert.equal(/\|&|;;&/.test(line), false, `Bash 4+ operator at ${filePath}:${ln}`)
    assert.equal(/\bsed\s+-i\b|\breadlink\s+-f\b|\bgrep\s+-[a-zA-Z]*P\b/.test(line), false, `GNU-only flag at ${filePath}:${ln}`)
  })
}

test('Repository audit and install.sh LF, no-BOM, syntax, and stdin pipe (curl | bash) check', { skip: !BASH_PATH }, () => {
  assertCleanFilesInDir(REPO_ROOT)
  assertBash32Portable(SH_INSTALLER_PATH)
  const bytes = fs.readFileSync(SH_INSTALLER_PATH)
  assert.notEqual(bytes[0], 0xef, 'install.sh must not have a UTF-8 BOM')
  assert.equal(bytes.includes(0x0d), false, 'install.sh must use LF line endings only')

  const syntax = spawnSync(BASH_PATH, ['-n', toBashPath(SH_INSTALLER_PATH)], { encoding: 'utf8' })
  assert.equal(syntax.status, 0, syntax.stderr)

  const sb = createPosixSandbox()
  try {
    const posixHome = toBashPath(sb.home)
    const piped = spawnSync(BASH_PATH, ['-s'], {
      input: bytes,
      encoding: 'utf8',
      env: {
        ...process.env,
        HOME: posixHome,
        KA_TEST_OS: 'Linux',
        KA_TEST_HOME: posixHome,
        KA_TEST_CLI_PATH: toBashPath(sb.mockCli),
        KA_TEST_APP_PATH: 'NONE',
      },
    })
    assert.equal(piped.status, 0, piped.stderr)
    assert.equal(fs.existsSync(path.join(sb.binDir, 'agy-ka')), true)
  } finally {
    fs.rmSync(sb.root, { recursive: true, force: true })
  }
})
