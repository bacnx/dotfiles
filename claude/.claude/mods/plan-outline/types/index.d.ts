export type Section = { title: string; body: string; itemCount: number }
export type Plan = { title: string; sections: Section[] }
/** The plan file Claude last named or wrote; `plan` is null until it exists. */
export type Source = { path: string | null; plan: Plan | null }
/** `open` is the index of the one open section. */
export type PlanView = { open: number | null; isAllOpen: boolean }

declare module 'claude-code' {
  interface PluginState {
    'plan-outline': { source: Shaped<Source>; view: Shaped<PlanView> }
  }
}
