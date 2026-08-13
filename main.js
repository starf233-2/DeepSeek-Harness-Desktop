'use strict'
const { app, BrowserWindow, dialog, shell } = require('electron')
const { spawn } = require('child_process')
const path = require('path')
const fs = require('fs')
const os = require('os')

const HARNESS_BIN = path.join('apps', 'cli', 'lib', 'bin.js')
const MIN_NODE = 22.19

function harnessRoot() {
  if (app.isPackaged) return path.join(process.resourcesPath, 'harness')
  return path.join(__dirname, 'staging', 'harness')
}

function nodeMajor(nodeVersion) {
  const m = /^v?(\d+)\.(\d+)/.exec(String(nodeVersion))
  return m ? Number(m[1]) : 0
}

function nodeSatisfies(version) {
  const m = /^v?(\d+)\.(\d+)/.exec(String(version))
  if (!m) return false
  const major = Number(m[1])
  const minor = Number(m[2])
  return (major === 22 && minor >= 19) || major >= 24
}

async function findNodeExecutable() {
  // 1) Electron's bundled Node (>= 22.19) via ELECTRON_RUN_AS_NODE
  if (nodeSatisfies(process.versions.node)) {
    return { exe: process.execPath, runAsNode: true, version: process.versions.node }
  }
  // 2) system node
  const candidates = [
    process.env.DSH_NODE,
    'node',
    path.join(process.env.ProgramFiles || '', 'nodejs', 'node.exe'),
    path.join(process.env.LOCALAPPDATA || '', 'Programs', 'nodejs', 'node.exe'),
  ].filter(Boolean)
  for (const cand of candidates) {
    try {
      const { execFileSync } = require('child_process')
      const out = execFileSync(cand, ['--version'], { timeout: 8000 }).toString().trim()
      if (nodeSatisfies(out)) return { exe: cand, runAsNode: false, version: out }
    } catch { /* try next */ }
  }
  return null
}

let child = null
let mainWindow = null
let loadingWindow = null

function showError(title, message) {
  dialog.showErrorBox(title, message)
  app.exit(1)
}

function killChild() {
  if (child && !child.killed) {
    try { child.kill() } catch { /* already gone */ }
  }
}

function spawnHarness(root, node) {
  const env = Object.assign({}, process.env)
  env.DSH_TELEMETRY_DISABLED = env.DSH_TELEMETRY_DISABLED || '1'
  if (node.runAsNode) env.ELECTRON_RUN_AS_NODE = '1'
  // --expose-internals lets the harness loader access Node's internal ESM loader
  // without the version-sensitive node-addon-require-builtin native addon.
  const args = ['--expose-internals', path.join(root, HARNESS_BIN), 'web', '--port', '0']
  return spawn(node.exe, args, {
    cwd: root,
    env,
    windowsHide: true,
    stdio: ['ignore', 'pipe', 'pipe'],
  })
}

function createWindow(url) {
  mainWindow = new BrowserWindow({
    width: 1280,
    height: 860,
    minWidth: 900,
    minHeight: 640,
    show: false,
    autoHideMenuBar: true,
    icon: path.join(__dirname, 'app-icon.png'),
    webPreferences: {
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      spellcheck: false,
    },
  })
  mainWindow.webContents.setWindowOpenHandler(({ url: target }) => {
    if (/^https?:/i.test(target)) shell.openExternal(target)
    return { action: 'deny' }
  })
  mainWindow.webContents.on('will-navigate', (event, target) => {
    const appOrigin = new URL(url).origin
    if (!target.startsWith(appOrigin)) {
      event.preventDefault()
      if (/^https?:/i.test(target)) shell.openExternal(target)
    }
  })
  mainWindow.on('closed', () => {
    mainWindow = null
    killChild()
    app.quit()
  })
  mainWindow.loadURL(url)
  mainWindow.once('ready-to-show', () => {
    mainWindow.show()
    if (loadingWindow) { loadingWindow.destroy(); loadingWindow = null }
  })
}

function createLoadingWindow() {
  loadingWindow = new BrowserWindow({
    width: 480,
    height: 300,
    frame: false,
    resizable: false,
    show: true,
    icon: path.join(__dirname, 'app-icon.png'),
    webPreferences: { contextIsolation: true, nodeIntegration: false, sandbox: true },
  })
  const html = `<!doctype html><html><head><meta charset="utf-8"><style>
    html,body{height:100%;margin:0;background:#10131a;color:#e6e9ef;display:flex;align-items:center;justify-content:center;font-family:"Microsoft YaHei",system-ui,sans-serif}
    .box{text-align:center}.t{font-size:20px;font-weight:700;margin-bottom:12px}.s{font-size:13px;color:#9aa3b2}
    .sp{width:34px;height:34px;border:3px solid #2a3142;border-top-color:#4f9cf9;border-radius:50%;animation:r 0.9s linear infinite;margin:0 auto 18px}
    @keyframes r{to{transform:rotate(360deg)}}
  </style></head><body><div class="box"><div class="sp"></div><div class="t">DeepSeek Harness 启动中…</div><div class="s">正在初始化本地服务，请稍候</div></div></body></html>`
  loadingWindow.loadURL('data:text/html;charset=utf-8,' + encodeURIComponent(html))
}

async function start() {
  const root = harnessRoot()
  if (!fs.existsSync(path.join(root, HARNESS_BIN))) {
    showError('DeepSeek Harness', `未找到运行程序：\n${path.join(root, HARNESS_BIN)}`)
    return
  }
  const node = await findNodeExecutable()
  if (!node) {
    showError('DeepSeek Harness', '未找到可用的 Node.js 运行时（需要 Node >= 22.19）。\n请安装 Node.js 后重试。')
    return
  }
  createLoadingWindow()
  child = spawnHarness(root, node)
  let output = ''
  child.stdout.on('data', (chunk) => {
    output += chunk.toString()
    const match = /http:\/\/127\.0\.0\.1:(\d+)/.exec(output)
    if (match) {
      const url = match[0]
      if (!mainWindow) createWindow(url)
    }
  })
  child.stderr.on('data', (chunk) => {
    output += chunk.toString()
  })
  child.on('error', (err) => {
    showError('DeepSeek Harness', `无法启动后台服务：\n${err.message}`)
  })
  child.on('exit', (code, signal) => {
    if (mainWindow) {
      mainWindow.destroy()
      showError('DeepSeek Harness', `后台服务已退出（code=${code}）。\n\n${output.slice(-800)}`)
    }
  })
  setTimeout(() => {
    if (!mainWindow && child && child.exitCode === null) {
      showError('DeepSeek Harness', `后台服务启动超时。\n\n${output.slice(-800)}`)
    }
  }, 90000)
}

app.on('window-all-closed', () => { app.quit() })
app.on('before-quit', killChild)
app.whenReady().then(() => {
  app.setAppUserModelId('com.deepseek.harness.desktop')
  start()
})
