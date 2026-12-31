import { WORKFLOWS, advanceWorkflow, currentStep, startWorkflow } from '../src/workflows.mjs';

const roles = {
  issuer: { kicker: 'ISSUER WORKSPACE', title: 'Approve a clean financing record.', copy: 'Confirm the canonical invoice facts, assignable ceiling and eligible counterparties before any claim is funded.', one: 'Canonical invoice face', two: 'Assignable ceiling', three: 'Counterparty terms' },
  supplier: { kicker: 'SUPPLIER WORKSPACE', title: 'Accept the right capital.', copy: 'Review the offer you consented to, while the rest of the financing book stays outside your view.', one: 'Accepted consideration', two: 'Your residual', three: 'Offer consent' },
  financier: { kicker: 'FINANCIER WORKSPACE', title: 'Fund with confidence.', copy: 'See only the claim you are funding, its signed ceiling and the repayment state that protects your position.', one: 'Your funded claim', two: 'Signed ceiling', three: 'Repayment status' },
  debtor: { kicker: 'DEBTOR WORKSPACE', title: 'Repay exactly once.', copy: 'Confirm the obligation, return the exact amount and receive a clear outcome without exposing other parties’ terms.', one: 'Your repayment', two: 'Refundable balance', three: 'Settlement gate' }
};

const panel = document.querySelector('#rolePanel');
const note = document.querySelector('#previewNote');
let activeRole = 'issuer';
let workflow = startWorkflow(activeRole);
const tabList = document.querySelector('.role-tabs');
const tabs = [...tabList.querySelectorAll('.role-tab')];
const workflows = new Map([[activeRole, workflow]]);
const checklist = document.createElement('ol');
checklist.className = 'workflow-checklist';
checklist.setAttribute('aria-label', 'Workspace steps');
document.querySelector('.flow-status').before(checklist);
const visibility = {
  issuer: ['Issuer', 'Issuer and protocol', 'Eligible counterparties'],
  supplier: ['Supplier', 'Supplier', 'Supplier and offer parties'],
  financier: ['This financier', 'Eligible offer parties', 'This financier'],
  debtor: ['Debtor', 'Debtor', 'Debtor']
};

panel.setAttribute('role', 'tabpanel');
panel.tabIndex = 0;
for (const tab of tabs) {
  tab.id = `role-${tab.dataset.role}`;
  tab.setAttribute('aria-controls', panel.id);
}

function renderWorkflow() {
  const steps = WORKFLOWS[activeRole];
  const step = currentStep(workflow);
  checklist.replaceChildren(...steps.map((item, index) => {
    const row = document.createElement('li');
    const complete = workflow.complete || index < workflow.index;
    row.textContent = complete ? `${item.label} · Complete in preview` : item.label;
    if (!complete && index === workflow.index) row.setAttribute('aria-current', 'step');
    return row;
  }));
  document.querySelector('#flowCount').textContent = workflow.complete ? `${steps.length} / ${steps.length}` : `${workflow.index + 1} / ${steps.length}`;
  document.querySelector('#flowStep').textContent = step ? step.label : 'Workflow complete';
  document.querySelector('#flowHint').textContent = step ? step.detail : 'No live action is enabled in this preview.';
  document.querySelector('#panelAction').firstChild.textContent = step ? `${step.label} ` : 'Restart preview ';
}

function setRole(role) {
  activeRole = role;
  workflow = workflows.get(role) ?? startWorkflow(role);
  const data = roles[role];
  document.querySelector('#roleKicker').textContent = data.kicker;
  document.querySelector('#roleTitle').textContent = data.title;
  document.querySelector('#roleCopy').textContent = data.copy;
  document.querySelector('#fieldOne').textContent = data.one;
  document.querySelector('#fieldTwo').textContent = data.two;
  document.querySelector('#fieldThree').textContent = data.three;
  panel.querySelectorAll('.table-row:not(.table-header)').forEach((row, index) => {
    row.children[1].textContent = visibility[role][index];
    row.children[2].textContent = 'Preview';
  });
  panel.setAttribute('aria-labelledby', `role-${role}`);
  tabs.forEach((tab) => {
    const active = tab.dataset.role === role;
    tab.classList.toggle('active', active);
    tab.setAttribute('aria-selected', active ? 'true' : 'false');
    tab.tabIndex = active ? 0 : -1;
  });
  note.hidden = true;
  renderWorkflow();
}

tabs.forEach((tab) => tab.addEventListener('click', () => setRole(tab.dataset.role)));
tabList.addEventListener('keydown', (event) => {
  const index = tabs.indexOf(event.target);
  if (index < 0) return;
  const offsets = { ArrowLeft: -1, ArrowUp: -1, ArrowRight: 1, ArrowDown: 1 };
  const next = event.key === 'Home' ? 0 : event.key === 'End' ? tabs.length - 1
    : offsets[event.key] ? (index + offsets[event.key] + tabs.length) % tabs.length : -1;
  if (next < 0) return;
  event.preventDefault();
  setRole(tabs[next].dataset.role);
  tabs[next].focus();
});

function advancePreview() {
  if (workflow.complete) workflow = startWorkflow(activeRole);
  else workflow = advanceWorkflow(workflow);
  workflows.set(activeRole, workflow);
  renderWorkflow();
  note.textContent = 'Simulated preview only — workflow state changed locally. No wallet, chain, transaction or live confidentiality claim is active.';
  note.hidden = false;
  panel.scrollIntoView({ behavior: 'smooth', block: 'center' });
}

function openWorkspace() {
  tabs.find((tab) => tab.dataset.role === activeRole).focus();
  document.querySelector('#roles').scrollIntoView();
}

document.querySelector('#previewButton').addEventListener('click', openWorkspace);
document.querySelector('#heroPreview').addEventListener('click', openWorkspace);
document.querySelector('#panelAction').addEventListener('click', advancePreview);
setRole(activeRole);
