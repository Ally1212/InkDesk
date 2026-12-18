import assert from 'node:assert/strict'
import test from 'node:test'
import { format } from '../src/markdown-cleanup.mjs'

const cleanup = (source, suggestTitle = true) => format(source, suggestTitle, false)

test('organizes a product update using a title, compact lists, and a status table', () => {
  const source = [
    '##四款应用周报', '', '', '*   健康记录：补完多语言回归', '*   OCR：验证识别规则和付费页', '',
    '| 应用 | 本周进度 |', '| 下载工具 | 核对稳定性 |', '| 趣味电量 | 补齐小组件预览 |', '',
  ].join('\n')
  const expected = [
    '- 健康记录：补完多语言回归', '- OCR：验证识别规则和付费页', '',
    '| 应用 | 本周进度 |', '| --- | --- |', '| 下载工具 | 核对稳定性 |', '| 趣味电量 | 补齐小组件预览 |', '',
  ].join('\n')
  assert.deepEqual(cleanup(source), { body: expected, title: '四款应用周报' })
  assert.deepEqual(format(expected, false, false, '四款应用周报'), { body: expected, title: '' })
})

test('converts repeated meeting fields into a table without swapping rows or values', () => {
  const source = [
    '# 门店试点复盘', '',
    '- 负责人：林帆；事项：检查签到失败记录；期限：周五',
    '- 负责人：赵宁；事项：复核晚间排班和客流；期限：下周一', '',
    '额外备注：周末安排维持原计划。', '',
  ].join('\n')
  const result = cleanup(source)
  assert.equal(result.title, '门店试点复盘')
  assert.ok(result.body.includes([
    '| 负责人 | 事项 | 期限 |', '| --- | --- | --- |',
    '| 林帆 | 检查签到失败记录 | 周五 |', '| 赵宁 | 复核晚间排班和客流 | 下周一 |',
  ].join('\n')))
  assert.ok(result.body.endsWith('额外备注：周末安排维持原计划。\n'))
  assert.deepEqual(format(result.body, false, false, result.title), { body: result.body, title: '' })
})

test('keeps an engineering article with YAML, code, links, hard breaks and complex tables intact', () => {
  const source = '\uFEFF' + [
    '---', 'title: 服务迁移手记', 'tags: [infra, release]', '---', '# 服务迁移手记', '',
    '下面保留手动换行。  ', '此行含 [检查文档](https://example.com/migrate) 和 `a|b`。', '',
    '```sh', '##不应转成标题', '', '*   不应改动代码', 'printf "%s" "x | y"', '```', '',
    '> 引用原文：安全检查仍需人工复核。', '', '- [x] 检查备份', '  - 保留嵌套说明', '',
    '| 参数 | 说明 |', '| :--- | ---: |', '| a\\|b | 允许 2 个值 |', '',
  ].join('\r\n')
  assert.deepEqual(cleanup(source, false), { body: source, title: '' })
})

test('preserves standalone hashtags, ambiguous prose and timeline entries', () => {
  const source = '#话题\n\n周五 | 管理部\n周六 | 外出\n\n* 普通条目\n+ 另一个独立列表\n'
  assert.equal(cleanup(source, false).body, source.replace('\n+ 另一个', '\n\n+ 另一个'))
  const timeline = '# 灵感 · 2026-12-18\n\n## 时间线\n\n### 09:10:20\n\n> ##想到一个点\n> | x | y |\n> | a | b |\n'
  assert.deepEqual(format(timeline, false, true), { body: timeline, title: '' })
  const crlf = '\uFEFF---\r\ntitle: 原稿\r\n---\r\n##项目记录\r\n'
  assert.deepEqual(cleanup(crlf), { body: crlf.replace('##项目', '## 项目'), title: '项目记录' })
})

test('derives a short title from the opening paragraph and the first bullet', () => {
  assert.equal(cleanup('短途旅行预算。下午再约时间讨论。').title, '短途旅行预算')
  assert.equal(cleanup('- 旅行路线备选\n- 统一车站集合时间\n').title, '旅行路线备选')
  assert.equal(cleanup(' `123` ').title, '')
})


test('removes editor-made blank blocks and a leading heading that repeats the document title', () => {
  const raw = '## 垃圾\n\n<br />\n\n什么是垃圾\n\n<br />\n\n<br />\n\n我不懂\n\n\n\n'
  const expected = '什么是垃圾\n\n我不懂\n'
  assert.equal(format(raw, false, false, '垃圾').body, expected)
  assert.equal(format(expected, false, false, '垃圾').body, expected)
  assert.equal(format('## 垃圾\n', false, false, '垃圾').body, '## 垃圾\n')
  assert.equal(format('## 垃圾\n\n[返回](#垃圾)\n', false, false, '垃圾').body,
    '## 垃圾\n\n[返回](#垃圾)\n')
})

test('tidies mixed-language prose while keeping diagnostic text and meaningful breaks', () => {
  const raw = [
    '## 项目这边', '', '两个模块正常推进，已收到bug反馈。', '', '检测cvev dev dfs  sdv',
    '', '<br />', '', '<br>', '', '## 下一步', '', '继续验证。  ', '保留手工换行。',
    '', '> <br />', '', '```sh', '<br />', 'echo a  b', '```', '',
  ].join('\r\n')
  const expected = [
    '## 项目这边', '', '两个模块正常推进，已收到 bug 反馈。', '', '检测 cvev dev dfs sdv', '',
    '## 下一步', '', '继续验证。  ', '保留手工换行。', '',
    '> <br />', '', '```sh', '<br />', 'echo a  b', '```', '',
  ].join('\r\n')
  assert.equal(format(raw, false, false, '进度记录').body, expected)
  assert.equal(format(expected, false, false, '进度记录').body, expected)
})

test('preserves inline and nested break markers and unrelated headings', () => {
  const raw = '## 子标题\n\n地址一<br />地址二\n\n- <br />\n\n<br />\n\n## 同名标题\n\n正文。\n'
  const expected = raw.replace('\n<br />\n\n## 同名', '\n## 同名')
  assert.equal(format(raw, false, false, '同名标题').body, expected)
  const identifiers = '#Dev日志\n\n联系 @团队Support 或打开 /项目/Dev日志\n'
  assert.equal(format(identifiers, false, false, '备忘').body, identifiers)
})
