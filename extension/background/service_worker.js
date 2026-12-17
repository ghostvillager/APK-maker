// 拡張機能IDは chrome.runtime.id で取得できる（共有・デバッグ用）

chrome.runtime.onInstalled.addListener(() => {
  chrome.storage.local.get(["catalog"], (r) => {
    if (!r.catalog) {
      chrome.storage.local.set({
        catalog: { version: 1, folders: ["未分類"], items: [] },
        settings: { shareUrl: "", writeUrl: "" },
      });
    }
  });
});

chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (msg?.type === "GET_EXTENSION_ID") {
    sendResponse({ id: chrome.runtime.id });
    return true;
  }
  return false;
});
