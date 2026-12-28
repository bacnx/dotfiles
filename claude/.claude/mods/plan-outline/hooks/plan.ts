import type { Plan, Section } from '../types'

// Plans use `## Title` for sections, or a line that is only bold text, with an
// optional aside: `**Known limits** (from a test run)`.
const HEADING = /^##\s+(.+?)\s*#*$/
const BOLD_LINE = /^\*\*([^*]+)\*\*(\s+\([^)]*\))?$/
const TITLE = /^#\s+(.+?)\s*#*$/
const FENCE = /^\s*(`{3,}|~{3,})/
const ITEM = /^\s*([-*+]|\d+[.)])\s+/

const plain = (text: string) => text.replace(/[`*]/g, '').replace(/:$/, '')

export function parsePlan(markdown: string): Plan {
  let title = ''
  let fence = ''
  let body: string[] = []
  let section: Section = { title: 'Overview', body: '', itemCount: 0 }
  const sections: Section[] = []

  const close = () => {
    const text = body.join('\n').replace(/^\n+|\s+$/g, '')
    // The overview exists only when text comes before the first heading.
    if (text || section.title !== 'Overview') sections.push({ ...section, body: text })
    body = []
  }

  // The drawing refuses control characters other than tab and newline.
  const clean = markdown.replace(/\r\n?/g, '\n').replace(/[\x00-\x08\x0b-\x1f\x7f]/g, '')

  for (const line of clean.split('\n')) {
    const mark = FENCE.exec(line)?.[1]
    if (fence) {
      if (mark?.startsWith(fence) && line.trim() === mark) fence = ''
    } else if (mark) {
      fence = mark
    } else {
      const name = TITLE.exec(line)?.[1]
      if (name && !title) {
        title = plain(name)
        continue
      }
      const bold = BOLD_LINE.exec(line.trim())
      const heading = HEADING.exec(line)?.[1] ?? (bold && bold[1] + (bold[2] ?? ''))
      if (heading) {
        close()
        section = { title: plain(heading), body: '', itemCount: 0 }
        continue
      }
      if (ITEM.test(line)) section.itemCount++
    }
    body.push(line)
  }
  close()

  return { title: title || 'Plan', sections }
}
