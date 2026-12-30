import { dirname, resolve as pathResolve } from 'path';
import { fileURLToPath } from 'url';


const __fn_state = fileURLToPath(import.meta.url);

export const projectRoot = process.env.V8_PROJECT_ROOT ? pathResolve(process.env.V8_PROJECT_ROOT) : process.cwd();


export const resolveProjectPath = (p) => pathResolve(projectRoot, p);






export let browser = null;
export let page = null;
export let sessionPrefix = null;
export let seanceId = null;
export let recorder = null;
export let lastCaptions = [];
export let lastRecordingDuration = null;
export let highlightMode = false;
export let persistentUserDataDir = null;




export let preserveClipboard = true;
export let clipboardWarnLogged = false;

export const setBrowser = (v) => { browser = v; };
export const setPage = (v) => { page = v; };
export const setSessionPrefix = (v) => { sessionPrefix = v; };
export const setSeanceId = (v) => { seanceId = v; };
export const setRecorder = (v) => { recorder = v; };
export const setLastCaptions = (v) => { lastCaptions = v; };
export const setLastRecordingDuration = (v) => { lastRecordingDuration = v; };
export const setHighlightMode = (v) => { highlightMode = !!v; };
export const setPersistentUserDataDir = (v) => { persistentUserDataDir = v; };
export const setPreserveClipboard = (v) => { preserveClipboard = !!v; };
export const setClipboardWarnLogged = (v) => { clipboardWarnLogged = !!v; };









export const contexts = new Map();
export let activeContextName = null;





export let activeMode = null;

export const setActiveContextName = (v) => { activeContextName = v; };
export const setActiveMode = (v) => { activeMode = v; };





export const LOAD_TIMEOUT = 60000;
export const INIT_TIMEOUT = 60000;
export const ACTION_WAIT = 2000;
export const MAX_WAIT = 10000;
export const POLL_INTERVAL = 200;
export const STABLE_CYCLES = 3;




export const BUSY_MAX_WAIT = 60000;


export const EXT_ID = 'pbhelknnhilelbnhfpcjlcabhmfangik';






export const normYo = (s) => s.replace(/ё/gi, 'е').replace(/ /g, ' ');


export function isConnected() {
  if (!browser || !page || page.isClosed()) return false;

  if (typeof browser.isConnected === 'function') return browser.isConnected();

  return browser.browser()?.isConnected() ?? false;
}

export function ensureConnected() {
  if (!isConnected()) {
    throw new Error('Browser not connected. Call web_connect first.');
  }
}


export function getPage() {
  ensureConnected();
  return page;
}
