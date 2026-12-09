import http from 'node:http';
import { timingSafeEqual } from 'node:crypto';
import nodeFetch from 'node-fetch';
import { HttpsProxyAgent } from 'https-proxy-agent';
import { handleRequest } from './danmu_api/worker.js';
import { chooseEpisode, loadAvailableComments, matchesTitle, normalizeTitle, normalizeResponse } from './public-danmaku-model.mjs';

// Only this read-only loopback listener is started; upstream server.js is unused.
const token = process.env.KAZUMI_DANMU_TOKEN;
if (!token || token.length < 24) throw new Error('Missing private local token');
const expectedToken = Buffer.from(token);
const proxy = process.env.KAZUMI_HTTP_PROXY;
const agent = proxy ? new HttpsProxyAgent(proxy) : undefined;
globalThis.fetch = (url, options = {}) => {
  const deadline = AbortSignal.timeout(9000);
  const signal = options.signal ? AbortSignal.any([options.signal, deadline]) : deadline;
  return nodeFetch(url, { ...options, agent, signal });
};
const config = {
  TOKEN: token,
  ADMIN_TOKEN: `${token}-admin-disabled`,
  SOURCE_ORDER: process.env.KAZUMI_DANMU_SOURCES || 'bahamut',
  USE_BANGUMI_DATA: 'false',
  LOCAL_CACHE_ENABLED: 'false',
  TMDB_API_KEY: '',
  PROXY_URL: '',
  RATE_LIMIT_MAX_REQUESTS: '0',
  LOG_LEVEL: 'error',
};
const allowed = /^\/api\/v2\/(?:search\/episodes|bangumi\/[^/]+|comment\/\d+)$/;
const bgmMatches = new Map();

function authenticated(req) {
  const actual = Buffer.from(String(req.headers['x-kazumi-local-token'] || ''));
  return actual.length === expectedToken.length && timingSafeEqual(actual, expectedToken);
}

async function dispatch(url, origin) {
  const request = new Request(`${origin}/${token}${url.pathname}${url.search}`);
  return handleRequest(request, config, 'node', '127.0.0.1');
}

async function bangumiMatch(id, origin, providedTitle) {
  const cached = bgmMatches.get(id);
  if (cached != null) {
    const response = await dispatch(new URL(`/api/v2/bangumi/${cached}`, origin), origin);
    if (response.ok) return response;
    bgmMatches.delete(id);
  }

  const tried = new Set();
  async function searchExact(title) {
    if (!title || tried.has(title)) return null;
    tried.add(title);
    const search = new URL('/api/v2/search/episodes', origin);
    search.searchParams.set('anime', title);
    const result = await dispatch(search, origin);
    if (!result.ok) throw new Error('弹幕源检索暂时不可用');
    const data = await result.json();
    const exact = (data.animes || []).find(item =>
      normalizeTitle(item.animeTitle) === normalizeTitle(title));
    if (!exact) return null;
    const details = await dispatch(new URL(`/api/v2/bangumi/${exact.animeId}`, origin), origin);
    if (!details.ok) return null;
    if (bgmMatches.size >= 300) bgmMatches.delete(bgmMatches.keys().next().value);
    bgmMatches.set(id, exact.animeId);
    return details;
  }

  let match = await searchExact(providedTitle);
  if (match) return match;
  let subject;
  try {
    const response = await fetch(`https://api.bgm.tv/v0/subjects/${id}`, {
      headers: { 'User-Agent': 'KazumiPlayableTest/2.4.4 (local danmaku matching)' },
      signal: AbortSignal.timeout(12000),
    });
    if (!response.ok) throw new Error('Bangumi metadata request failed');
    subject = await response.json();
  } catch {
    return new Response(JSON.stringify({ success: false, errorMessage: '番剧资料连接失败，可在播放器手动搜索弹幕' }), { status: 502 });
  }
  for (const title of [subject.name_cn, subject.name]) {
    match = await searchExact(title);
    if (match) return match;
  }
  return new Response(JSON.stringify({ success: false, errorMessage: '公开来源没有匹配的弹幕，请手动选择弹幕源' }), { status: 404 });
}

async function episodeDanmaku(url, origin, episode) {
  const titles = ['title', 'originalTitle'].map(key => url.searchParams.get(key)?.trim().slice(0, 200)).filter(Boolean);
  const tried = new Set();
  let successfulSearch = false;
  let checkedEpisode = false;
  const airYear = Number(url.searchParams.get('airYear'));
  const playbackTitle = url.searchParams.get('episodeTitle')?.slice(0, 200);
  for (const title of new Set(titles)) {
    const search = new URL('/api/v2/search/episodes', origin);
    search.searchParams.set('anime', title);
    let rows;
    try {
      const response = await dispatch(search, origin);
      if (!response.ok) continue;
      const data = await response.json();
      if (data.success === false || !Array.isArray(data.animes)) continue;
      rows = data.animes;
      successfulSearch = true;
    } catch { continue; }
    const candidates = rows.filter(row =>
      matchesTitle(row.animeTitle, title, airYear) && !tried.has(row.animeId));
    const loaded = await loadAvailableComments(candidates.slice(0, 4), async candidate => {
      tried.add(candidate.animeId);
      const details = await dispatch(new URL(`/api/v2/bangumi/${candidate.animeId}`, origin), origin);
      if (!details.ok) throw new Error('episode list unavailable');
      const data = await details.json();
      if (!Array.isArray(data.bangumi?.episodes)) throw new Error('invalid episode list');
      const selected = chooseEpisode(data.bangumi.episodes, episode, playbackTitle);
      if (!selected) {
        checkedEpisode = true;
        return [];
      }
      const commentUrl = new URL(`/api/v2/comment/${selected.episodeId}`, origin);
      commentUrl.searchParams.set('withRelated', 'true');
      const comments = await dispatch(commentUrl, origin);
      if (!comments.ok) throw new Error('comments unavailable');
      const payload = await comments.json();
      if (!Array.isArray(payload.comments)) throw new Error('invalid comments');
      checkedEpisode = true;
      return payload.comments;
    });
    if (loaded) return Response.json({ success: true, ...loaded });
  }
  if (checkedEpisode || (successfulSearch && tried.size === 0)) {
    return Response.json({ success: true, animeId: 0, comments: [] });
  }
  return Response.json({
    success: false, errorMessage: '公开弹幕暂不可用，可在播放器手动搜索',
  }, { status: 502 });
}

const server = http.createServer(async (req, res) => {
  try {
    if (req.method !== 'GET' || !authenticated(req)) {
      res.writeHead(403).end();
      return;
    }
    const origin = `http://127.0.0.1:${server.address().port}`;
    const url = new URL(req.url, origin);
    if (url.pathname === '/health') {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ ready: true, sources: config.SOURCE_ORDER, readonly: true }));
      return;
    }
    const bgm = url.pathname.match(/^\/api\/v2\/bangumi\/bgmtv\/(\d+)$/);
    if (!bgm && !allowed.test(url.pathname)) {
      res.writeHead(404).end();
      return;
    }
    const episode = Number(url.searchParams.get('episode'));
    if (bgm && Number.isSafeInteger(episode) && episode > 0) {
      const response = await episodeDanmaku(url, origin, episode);
      const data = normalizeResponse(await response.json());
      res.writeHead(response.status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
      res.end(JSON.stringify(data));
      return;
    }
    const response = bgm ? await bangumiMatch(bgm[1], origin, url.searchParams.get('title')?.trim().slice(0, 200)) : await dispatch(url, origin);
    const body = JSON.stringify(normalizeResponse(await response.json()));
    res.writeHead(response.status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
    res.end(body);
  } catch (error) {
    res.writeHead(502, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ success: false, errorMessage: '公开弹幕来源请求失败', detail: String(error?.message || error) }));
  }
});
server.listen(0, '127.0.0.1', () => {
  console.log(`KAZUMI_DANMU_READY ${JSON.stringify({ port: server.address().port })}`);
});
process.stdin.resume();
process.stdin.on('end', () => server.close(() => process.exit(0)));
