import test from 'node:test';
import assert from 'node:assert/strict';
import { chooseEpisode, matchesTitle, normalizeTitle, normalizeResponse } from './public-danmaku-model.mjs';

test('season two never automatically matches season one', () => {
  const seasonOne = normalizeTitle('葬送的芙莉莲(2023)【动漫】from bahamut');
  assert.equal(seasonOne, normalizeTitle('葬送的芙莉莲'));
  assert.notEqual(seasonOne, normalizeTitle('葬送的芙莉莲 第二季(2026)【动漫】from bahamut'));
});
test('preserves backend episode IDs while converting their JSON types', () => {
  const value = normalizeResponse({ bangumi: { animeId: '35241', episodes: [{ episodeId: '10030' }] } });
  assert.equal(value.bangumi.episodes[0].episodeId, 10030);
});
test('public source tags work with existing player source switches', () => {
  const value = normalizeResponse({ comments: [{p:'1.0,1,16777215,[bahamut]',m:'test'}] });
  assert.equal(value.comments[0].p, '1.0,1,16777215,[Gamer]');
});

test('recognizes Tencent titles and season variants while excluding a different year', () => {
  assert.ok(matchesTitle('一人之下 第6季(2026) from tencent', '一人之下 第六季', 2026));
  assert.ok(matchesTitle('作品 第三期 from bilibili', '作品 第3季', 2026));
  assert.ok(!matchesTitle('作品 第三季(2019) from bilibili', '作品 第3季', 2026));
  assert.ok(!matchesTitle('作品 第二季 from tencent', '作品', 2026));
});

test('selects the exact later episode in a season even with inserted trailers', () => {
  const trailer = { episodeTitle: '第3话 预告', episodeNumber: 3 };
  const actual = { episodeTitle: '第6季 第3话', episodeNumber: 4 };
  assert.equal(chooseEpisode([trailer, actual], 3), actual);
  assert.equal(chooseEpisode([trailer, actual], 3, '第3话 预告'), trailer);
  assert.equal(chooseEpisode([trailer, actual], 4), null);
});

test('generated indices cannot select a different explicitly numbered episode', () => {
  const episodes = [
    { episodeTitle: '第13话', episodeNumber: 1 },
    { episodeTitle: '第14话', episodeNumber: 2 },
  ];
  assert.equal(chooseEpisode(episodes, 14), episodes[1]);
  assert.equal(chooseEpisode(episodes, 2), null);
  assert.equal(chooseEpisode([{ episodeTitle: '序章' }], 1)?.episodeTitle, '序章');
});
