import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { PlanView, Source } from '../types'
import { parsePlan } from './plan'

const PANE = 'plan-outline'
const NO_SOURCE: Source = { path: null, plan: null }
const START: PlanView = { open: 0, isAllOpen: false }

const source = atom({ plugin: 'plan-outline', key: 'source' } as const, NO_SOURCE, {
  shape: 'source-1',
})
const view = atom({ plugin: 'plan-outline', key: 'view' } as const, START, {
  shape: 'view-2',
})

const toggle = (now: PlanView, index: number): PlanView => ({
  open: !now.isAllOpen && now.open === index ? null : index,
  isAllOpen: false,
})

async function load($: EngineInterface, path: string) {
  // Plan mode names its file before Claude writes it, so a failed read is normal.
  const text = await $.fs.read(path).catch(() => null)
  const before = await read($, source)
  await update($, source, () => ({ path, plan: text?.trim() ? parsePlan(text) : null }))
  if (before.path !== path) await update($, view, () => START)
}

// Called with every file Claude writes; loads it when it is the plan.
async function follow($: EngineInterface, path: string) {
  const isKnown = path === (await read($, source)).path
  // Outside plan mode, Claude drafts a plan for review in the session's folder.
  const draft = `/${await $.session.id()}-drafts/plan-for-review.md`
  if (isKnown || path.endsWith(draft)) await load($, path)
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({
      name: 'plan-outline',
      description: "Show Claude's current plan as a foldable outline",
    })

    return next(e)
  })

  // A subagent has a plan file of its own; follow the main conversation only.
  for (const type of ['plan_mode', 'plan_mode_reentry'] as const) {
    on('prompt.attachment', { type }, async ($, e, next) => {
      const path = e.detail?.planFilePath
      if (path && !e.agentId) await load($, path)

      return next(e)
    })
  }

  // Two hooks, not a loop: a union of tool names is too deep for the type checker.
  on('tool.call', { tool: 'Write' }, async ($, e, next) => {
    const ran = await next(e)
    if (ran.deny === undefined && !ran.isError) await follow($, e.file_path)

    return ran
  })

  on('tool.call', { tool: 'Edit' }, async ($, e, next) => {
    const ran = await next(e)
    if (ran.deny === undefined && !ran.isError) await follow($, e.file_path)

    return ran
  })

  on('command.run', { command: 'plan-outline' }, async $ => {
    // Read again: the plan may have been edited by hand.
    const { path } = await read($, source)
    if (path) await load($, path)
    await $.ui.open({
      id: PANE,
      title: 'Plan',
      backgroundColor: 'transparent',
      focus: true,
    })

    return { text: 'Plan outline opened.' }
  })

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Button, Markdown, Text } = $.ui.resolve(e)
    const { plan } = await read($, source)
    const now = await read($, view)

    if (!plan) return <Text dimColor>No plan yet.</Text>

    return (
      <Box flexDirection="column">
        <Text weight="bold" color="planMode" wrap="truncate">
          {plan.title}
        </Text>

        <Box flexDirection="column" marginTop={1}>
          {plan.sections.map((section, index) => {
            const isOpen = now.isAllOpen || now.open === index

            return (
              <Box flexDirection="column">
                <Box justifyContent="space-between" gap={1}>
                  <Button
                    key={`section-${index}`}
                    plain
                    hotkey={index < 9 ? String(index + 1) : undefined}
                    onPress={() => update($, view, v => toggle(v, index))}
                  >
                    <Text weight={isOpen ? 'bold' : 'regular'}>
                      {isOpen ? '▾' : '▸'} {section.title}
                    </Text>
                  </Button>
                  {section.itemCount > 0 && (
                    <Box flexShrink={0}>
                      <Text dimColor>{section.itemCount}</Text>
                    </Box>
                  )}
                </Box>
                {isOpen && section.body && (
                  <Box paddingLeft={2} flexDirection="column">
                    <Markdown text={section.body} />
                  </Box>
                )}
              </Box>
            )
          })}
        </Box>

        <Box marginTop={1}>
          <Button
            key="all"
            plain
            hotkey="e"
            onPress={() =>
              update($, view, v => ({ ...v, isAllOpen: !v.isAllOpen }))
            }
          >
            {now.isAllOpen ? 'fold' : 'expand all'}
          </Button>
        </Box>
      </Box>
    )
  })
}
