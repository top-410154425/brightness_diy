/* webui.js
 * WebUI
 */

function exec(cmd) {
  return new Promise((resolve, reject) => {
    const cb = "ksu_cb_" + Date.now() + "_" + Math.random().toString(36).slice(2);
    window[cb] = (code, out, err) => {
      delete window[cb];
      code === 0 ? resolve(out) : reject(err || out);
    };
    try {
      ksu.exec(cmd, "{}", cb);
    } catch (e) {
      reject(e);
    }
  });
}

export { exec };
