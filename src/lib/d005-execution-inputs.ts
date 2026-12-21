// Bind a calculated result to exactly the inputs used in that execution.
export type ExecutionInputs = { company: File; counterparty: File; template: object; account: string; party: string; period: string; group: string | null }
export function sameExecutionInputs(a: ExecutionInputs | null,b: ExecutionInputs | null): boolean {
 return !!a && !!b && a.company===b.company && a.counterparty===b.counterparty && a.template===b.template && a.account===b.account && a.party===b.party && a.period===b.period && a.group===b.group
}
