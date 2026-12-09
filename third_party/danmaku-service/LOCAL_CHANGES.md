Based on huangxd-/danmu_api commit 619612b896f1a83b39a34d7e0775bf1711d0e45b.
The upstream AGPL-3.0 license is preserved. The plain JavaScript bridge and changes are included here.
Only the custom read-only 127.0.0.1 listener is launched. Upstream server.js is not launched.
Anonymous Bahamut/Bilibili/Tencent Video public sources are enabled; no DanDanPlay API identity or cookies are used.
Local requests require a random per-process token. The service exits when its parent stdin closes.
The existing user-configured proxy is passed only to public remote requests.
Web signing metadata is fetched publicly; a stale hard-coded web signing fallback is disabled.
