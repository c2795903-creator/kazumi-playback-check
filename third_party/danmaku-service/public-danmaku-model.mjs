import { simplized } from './danmu_api/utils/zh-util.js';

const seasonDigits = '零一二三四五六七八九';

function seasonNumber(text) {
  if (/^\d+$/.test(text)) return Number(text);
  const [tens, ones] = text.split('十');
  if (ones === undefined) return seasonDigits.indexOf(tens);
  return (tens ? seasonDigits.indexOf(tens) : 1) * 10 +
    (ones ? seasonDigits.indexOf(ones) : 0);
}

export function normalizeTitle(title) {
  return simplized(String(title).normalize('NFKC'))
    .replace(/\s*from\s+(?:bahamut|bilibili|tencent).*$/i, '')
    .replace(/【[^】]*】/g, '')
    .replace(/\((?:19|20)\d{2}\)/g, '')
    .replace(/第\s*(\d+|[一二三四五六七八九十]+)\s*[季期]/g,
      (_, number) => '第' + seasonNumber(number) + '季')
    .replace(/[^\p{L}\p{N}]/gu, '').toLowerCase();
}

export function matchesTitle(candidate, title, airYear) {
  const normalized = normalizeTitle(title);
  if (!normalized || normalizeTitle(candidate) !== normalized) return false;
  const year = Number(String(candidate).match(/[（(]((?:19|20)\d{2})[）)]/)?.[1]);
  return !airYear || !year || year === airYear;
}

export function normalizeResponse(data) {
  for (const anime of data.animes || []) {
    anime.animeId = Number(anime.animeId);
    for (const episode of anime.episodes || []) episode.episodeId = Number(episode.episodeId);
  }
  if (data.bangumi) {
    data.bangumi.animeId = Number(data.bangumi.animeId);
    for (const episode of data.bangumi.episodes || []) episode.episodeId = Number(episode.episodeId);
  }
  for (const comment of data.comments || []) {
    const parts = String(comment.p || '').split(',');
    parts[3] = (parts[3] || '').replace('[bahamut]', '[Gamer]').replace('[bilibili]', '[BiliBili]');
    comment.p = parts.join(',');
  }
  return data;
}


const specialEpisode = /预告|預告|特典|番外|总集篇|總集篇|特别篇|特別篇|\b(?:ova|oad|pv|trailer|sp|special)\b/i;

function episodeNumber(title) {
  const text = String(title).normalize('NFKC').trim();
  const match = text.match(/(?:^|[^\d.])(?:第\s*)?(\d+)\s*[集话話回]/)
    ?? text.match(/(?:^|[^a-z0-9])(?:s\d+\s*)?ep?\s*(\d+)(?=$|[^0-9.])/i)
    ?? text.match(/^第?\s*(\d+)(?:\s*[-:：]\s*.+)?$/);
  return match ? Number(match[1]) : null;
}

export function chooseEpisode(episodes, requested, playbackTitle = '') {
  if (!Array.isArray(episodes)) return null;
  if (specialEpisode.test(playbackTitle)) {
    const title = normalizeTitle(playbackTitle);
    return episodes.find(entry => normalizeTitle(entry.episodeTitle) === title) ?? null;
  }
  const regular = episodes.filter(entry => !specialEpisode.test(entry.episodeTitle));
  const numbered = regular.map(entry => [entry, episodeNumber(entry.episodeTitle)]);
  const exact = numbered.find(([, number]) => number === requested);
  if (exact) return exact[0];
  // The provider field is generated from row order. When labels disagree
  // with that order, using it can silently select a different episode.
  if (numbered.some(([, number]) => number !== null)) return null;
  return regular[requested - 1] ?? null;
}

export async function loadAvailableComments(candidates, load) {
  for (const candidate of candidates) {
    try {
      const comments = await load(candidate);
      const valid = comments.filter(row =>
        typeof row?.m === 'string' && row.m.trim() && typeof row.p === 'string' &&
        row.p.split(',').length >= 4 && Number.isFinite(Number(row.p.split(',')[0])));
      if (valid.length > 0) return { animeId: Number(candidate.animeId), comments: valid };
    } catch {
      // A failed provider must not prevent the next matched provider from loading.
    }
  }
  return null;
}
