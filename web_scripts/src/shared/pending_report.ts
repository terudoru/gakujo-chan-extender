import { visibleReferenceButton } from '../report_instructions/fields.js';
import { assignmentCode } from './assignment_rows.js';

// For a regular, unsubmitted report the list's 提出 action opens the
// instructions and editor. Never use an action from the editor itself.
export function pendingReportAction(row: { kind: string; status: string; code: string }, source: Element) {
  if (row.kind !== 'レポート' || row.status !== '未提出' || !assignmentCode.test(row.code) ||
      !source.matches('tr') || source.querySelector('input[value="確認"]')) return;
  const buttons = source.querySelectorAll<HTMLInputElement>('input[type=button][value="提出"]');
  if (buttons.length !== 1 || buttons[0].hasAttribute('formaction') || !visibleReferenceButton(buttons[0])) return;
  const args = buttons[0].getAttribute('onclick')?.trim().match(
    /^return\s+callEnqInfoSearch\('answer',\s*'(01)',\s*'(\d{1,12})',\s*'(\d{4})',\s*'(\d{1,8})',\s*'([A-Z0-9]+)'\);$/);
  if (args && args[5] === row.code) return { id: args.slice(1, 5).join('/'), args };
}
