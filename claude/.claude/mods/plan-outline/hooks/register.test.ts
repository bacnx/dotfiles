import { expect, test } from 'claude-code/testing'

import { parsePlan } from './plan'

const DRAFT = '/home/me/.claude/plans/s1-drafts/plan-for-review.md'
const PLAN = `# Sample plan: \`date picker\`

**Result:** a date picker.

## Morning
1. Read the dossier
2. Walk through the commits

## Fan-out
- Cherry-pick to the release branches
`

const PANE = {
  plugin: 'plan-outline',
  component: 'Pane',
  requestId: 'plan-outline',
  surface: 'terminal',
  props: {
    title: 'Plan',
    isFocused: true,
    bodyColumns: 50,
    placement: 'dock',
    scroll: { offset: 0, bodyRows: 30 },
    view: {},
  },
} as const

const RUN = {
  command: 'plan-outline',
  args: '',
  origin: { kind: 'composer' },
  presentation: { isFullscreen: true, columns: 160 },
} as const

test('parsePlan splits sections and leaves code blocks alone', () => {
  const plan = parsePlan(
    '# T\n**Check** (by hand)\n- a\n```sh\n## not a heading\n- not an item\n```\n### Sub\n## Empty\n',
  )

  expect(plan).toEqual({
    title: 'T',
    sections: [
      {
        title: 'Check (by hand)',
        body: '- a\n```sh\n## not a heading\n- not an item\n```\n### Sub',
        itemCount: 1,
      },
      { title: 'Empty', body: '', itemCount: 0 },
    ],
  })
  expect(parsePlan(PLAN).sections.map(s => s.title)).toEqual([
    'Overview',
    'Morning',
    'Fan-out',
  ])
})

test('a written draft fills the pane, and sections fold', async ($, on) => {
  on('session.id', () => ({ value: 's1' }))
  on('fs.read', () => ({ value: PLAN }))
  on('tool.call', () => ({ result: {} }))

  const ui = await $.ui.mount(PANE)
  const has = async (text: RegExp) =>
    !!(await ui.find({ type: 'Markdown', text }))
  expect((await ui.find({ type: 'Text' }))?.text).toBe('No plan yet.')

  await $.tool.call({ tool: 'Write', file_path: '/tmp/other.md', content: PLAN })
  expect((await ui.find({ type: 'Text' }))?.text).toBe('No plan yet.')

  await $.tool.call({ tool: 'Write', file_path: DRAFT, content: PLAN })
  expect((await ui.find({ type: 'Text' }))?.text).toBe('Sample plan: date picker')
  expect(await has(/a date picker/)).toBe(true)
  expect(await has(/Cherry-pick/)).toBe(false)

  await ui.press({ key: 'section-2' })
  expect(await has(/Cherry-pick/)).toBe(true)
  expect(await has(/a date picker/)).toBe(false)

  await ui.press({ key: 'section-2' })
  expect(await has(/Cherry-pick/)).toBe(false)

  await ui.press({ key: 'all' })
  expect(await has(/Read the dossier/)).toBe(true)
  expect(await has(/Cherry-pick/)).toBe(true)

  const keys = (await ui.findAll({ type: 'Button' })).map(b => b.props.hotkey)
  expect(keys).toEqual(['1', '2', '3', 'e'])
  await ui.unmount()
})

test('plan mode names the file, and the command reads it again', async ($, on) => {
  const path = '/plans/quiet-fox.md'
  let text: string | null = null
  const opened: unknown[] = []
  on('session.id', () => ({ value: 's1' }))
  on('fs.read', (_, e) => {
    if (text === null || e.path !== path) throw new Error('ENOENT')
    return { value: text }
  })
  on('prompt.attachment', (_, e) => ({ text: e.text }))
  on('ui.open', (_, e) => {
    opened.push(e.focus)
    return { value: { isPlaced: true } }
  })

  await $.prompt.attachment({
    type: 'plan_mode',
    text: 'Plan mode is on.',
    origin: { kind: 'engine' },
    detail: { reminder: 'full', planFilePath: path, hasPlan: false },
  })
  const ui = await $.ui.mount(PANE)
  expect((await ui.find({ type: 'Text' }))?.text).toBe('No plan yet.')

  text = PLAN
  await $.command.run(RUN)
  expect(opened).toEqual([true])
  expect((await ui.find({ type: 'Text' }))?.text).toBe('Sample plan: date picker')
  await ui.unmount()
})
