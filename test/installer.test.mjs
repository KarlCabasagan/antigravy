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

const ALLOWED_URL_PREFIXES = [
  'https://karulito-gateway.vercel.app',
  'https://github.com/KarlCabasagan/antigravy',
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
    } else if (/\.(mjs|js|ps1|cmd|vbs|md|json|txt)$/i.test(entry.name)) {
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

test('CLI-only install hides app version completely and supports enable/disable/uninstall', () => {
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

test('App-only install creates Antigravy Start Menu shortcut and hides CLI completely', () => {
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

test('Both CLI + App install sets up agy-ka and Antigravy together cleanly', () => {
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

test('Installer exits non-zero without writing files if neither CLI nor App is installed', () => {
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

test('Repository URL allowlist audit and UTF-8 no-BOM check for iex compatibility', () => {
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
