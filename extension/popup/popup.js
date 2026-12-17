const DEFAULT_FOLDER = "未分類";

function extractId(url) {
  const m = String(url).match(/\/status\/(\d+)/);
  if (m) return m[1];
  if (/^\d+$/.test(String(url).trim())) return String(url).trim();
  return "";
}

function loadState() {
  return new Promise((resolve) => {
    chrome.storage.local.get(["catalog", "settings"], (r) => {
      const catalog = r.catalog || { version: 1, folders: [DEFAULT_FOLDER], items: [] };
      const settings = r.settings || { shareUrl: "", writeUrl: "" };
      if (!catalog.folders?.length) catalog.folders = [DEFAULT_FOLDER];
      if (!Array.isArray(catalog.items)) catalog.items = [];
      resolve({ catalog, settings });
    });
  });
}

function saveState(catalog, settings) {
  return new Promise((resolve) => {
    chrome.storage.local.set({ catalog, settings }, resolve);
  });
}

function toUrlsTxt(catalog) {
  const by = {};
  for (const it of catalog.items) {
    const f = it.folder || DEFAULT_FOLDER;
    (by[f] ||= []).push(it.url);
  }
  const keys = Object.keys(by)
    .filter((k) => k !== DEFAULT_FOLDER)
    .sort()
    .concat(by[DEFAULT_FOLDER] ? [DEFAULT_FOLDER] : []);
  let out = "# urls.txt — 拡張機能からエクスポート\n\n";
  for (const f of keys) {
    out += `# folder: ${f}\n`;
    for (const u of by[f]) out += u + "\n";
    out += "\n";
  }
  return out;
}

function downloadText(filename, text) {
  const blob = new Blob([text], { type: "text/plain;charset=utf-8" });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = filename;
  a.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

function render(catalog, settings) {
  document.getElementById("shareUrl").value = settings.shareUrl || "";
  document.getElementById("writeUrl").value = settings.writeUrl || "";

  const sel = document.getElementById("folderSelect");
  const folders = [...new Set([...(catalog.folders || []), DEFAULT_FOLDER])];
  catalog.folders = folders;
  sel.innerHTML = folders.map((f) => `<option value="${f}">${f}</option>`).join("");

  const list = document.getElementById("list");
  document.getElementById("count").textContent = `(${catalog.items.length})`;
  list.innerHTML = catalog.items
    .slice()
    .reverse()
    .map((it, idx) => {
      const realIndex = catalog.items.length - 1 - idx;
      return `<div class="item" data-i="${realIndex}">
        <div class="meta"><div class="folder">[${it.folder || DEFAULT_FOLDER}]</div>${it.url}</div>
        <button type="button" class="del">削除</button>
      </div>`;
    })
    .join("");

  list.querySelectorAll(".del").forEach((btn) => {
    btn.onclick = async () => {
      const i = Number(btn.closest(".item").dataset.i);
      catalog.items.splice(i, 1);
      await saveState(catalog, settings);
      render(catalog, settings);
    };
  });
}

async function init() {
  document.getElementById("extId").textContent = `拡張ID: ${chrome.runtime.id}`;

  let { catalog, settings } = await loadState();
  render(catalog, settings);

  document.getElementById("addFolderBtn").onclick = async () => {
    const name = document.getElementById("newFolder").value.trim();
    if (!name) return;
    if (!catalog.folders.includes(name)) catalog.folders.push(name);
    document.getElementById("folderSelect").value = name;
    document.getElementById("newFolder").value = "";
    await saveState(catalog, settings);
    render(catalog, settings);
  };

  document.getElementById("addUrlBtn").onclick = async () => {
    let url = document.getElementById("urlInput").value.trim();
    const folder = document.getElementById("folderSelect").value || DEFAULT_FOLDER;
    const id = extractId(url);
    if (!id) {
      alert("ツイートURL（/status/数字）を入力してください");
      return;
    }
    if (!url.startsWith("http")) url = `https://x.com/i/status/${id}`;
    catalog.items = catalog.items.filter((x) => extractId(x.url) !== id);
    catalog.items.push({ id, url, folder });
    if (!catalog.folders.includes(folder)) catalog.folders.push(folder);
    document.getElementById("urlInput").value = "";
    await saveState(catalog, settings);
    render(catalog, settings);
  };

  document.getElementById("useTabBtn").onclick = async () => {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    const url = tab?.url || "";
    if (!extractId(url)) {
      alert("このタブはツイートURLではありません");
      return;
    }
    document.getElementById("urlInput").value = url.split("?")[0];
  };

  document.getElementById("exportUrlsBtn").onclick = () => {
    downloadText("urls.txt", toUrlsTxt(catalog));
  };
  document.getElementById("exportCatBtn").onclick = () => {
    downloadText("catalog.json", JSON.stringify(catalog, null, 2));
  };

  document.getElementById("pullBtn").onclick = async () => {
    settings.shareUrl = document.getElementById("shareUrl").value.trim();
    await saveState(catalog, settings);
    if (!settings.shareUrl) {
      alert("共有catalog.json のURLを入力してください");
      return;
    }
    try {
      const res = await fetch(settings.shareUrl + (settings.shareUrl.includes("?") ? "&" : "?") + "t=" + Date.now());
      if (!res.ok) throw new Error("HTTP " + res.status);
      const data = await res.json();
      if (!Array.isArray(data.items)) throw new Error("catalog形式が不正です");
      catalog = data;
      await saveState(catalog, settings);
      render(catalog, settings);
      alert("共有から読み込みました");
    } catch (e) {
      alert("読込失敗: " + e.message);
    }
  };

  document.getElementById("pushBtn").onclick = async () => {
    settings.writeUrl = document.getElementById("writeUrl").value.trim();
    settings.shareUrl = document.getElementById("shareUrl").value.trim();
    await saveState(catalog, settings);
    if (!settings.writeUrl) {
      alert("書込用APIが未設定です。まずは catalog.json / urls.txt を保存してPCで反映してください。");
      return;
    }
    try {
      const res = await fetch(settings.writeUrl, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(catalog),
      });
      if (!res.ok) throw new Error("HTTP " + res.status);
      alert("送信しました");
    } catch (e) {
      alert("送信失敗: " + e.message);
    }
  };

  // settings を入力時に保持
  for (const id of ["shareUrl", "writeUrl"]) {
    document.getElementById(id).addEventListener("change", async () => {
      settings.shareUrl = document.getElementById("shareUrl").value.trim();
      settings.writeUrl = document.getElementById("writeUrl").value.trim();
      await saveState(catalog, settings);
    });
  }
}

init();
