import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import vm from 'node:vm';

// Execute the compiler-generated UI update entry point. This tests explicit parent -> child
// updates, without pretending that the host VM reproduces Android's native state manager.
const compiled = new URL('../entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/screens/TasksScreen.ts', import.meta.url);
const code = await readFile(compiled, 'utf8').catch(error => { if (error.code === 'ENOENT') return ''; throw error; });
const presentation = await readFile(new URL('../entry/src/main/ets/services/HomeworkPresentation.ets', import.meta.url), 'utf8');
const clean = text => text.replace(/^import .*;\r?\n/gm, '').replace(/^export /gm, '');

function screen(tasks, initialFilter = 1) {
  let observer, nextId = 0, countText = '', rendered = [], searchChange, currentButton;
  const buttons = new Map(), children = new Map(), selected = [];
  class Property {
    constructor(value) { this.value = value; this.subscribers = new Set(); }
    get() { if (observer) this.subscribers.add(observer); return this.value; }
    set(value) { if (value === this.value) return; this.value = value; for (const run of [...this.subscribers]) run(); }
    reset(value) { this.set(value); }
  }
  class View {
    finalizeConstruction() {}
    observeComponentCreation2(callback) {
      const id = ++nextId; let initial = true;
      const run = () => { const previous = observer; observer = run;
        try { callback(id, initial); initial = false; } finally { observer = previous; } };
      run();
    }
    ifElseBranchUpdateFunction(_id, run) { run(); }
    forEachUpdateFunction(_id, items) { rendered = [...items].map(item => item.id); }
    updateStateVarsOfChildByElmtId(id, params) { Object.assign(children.get(id).params, params); }
    static create() {}
  }
  class Child {
    constructor(_parent, params, _storage, id) { this.params = params; children.set(id, this); }
  }
  const noop = () => {};
  const primitive = new Proxy({}, { get: () => noop });
  const Button = new Proxy({
    createWithLabel(label) { currentButton = { label }; buttons.set(label, currentButton); },
    backgroundColor(value) { currentButton.background = value; }, onClick(action) { currentButton.click = action; }
  }, { get: (target, key) => target[key] || noop });
  const Text = new Proxy({ create(value) { if (value.endsWith(' 项待完成')) countText = value; } }, { get: (target, key) => target[key] || noop });
  const TextInput = new Proxy({ onChange(action) { searchChange = action; } }, { get: (target, key) => target[key] || noop });
  const context = vm.createContext({ ViewPU: View, ObservedPropertySimplePU: Property,
    SynchedPropertySimpleOneWayPU: Property, SynchedPropertyObjectOneWayPU: Property,
    SynchedPropertyObjectTwoWayPU: Property, SynchedPropertySimpleTwoWayPU: Property,
    Button, Text, TextInput, Column: primitive, Row: primitive, If: primitive, ForEach: primitive, __Common__: primitive,
    TaskCard: Child, IconButton: Child, EmptyState: Child, ButtonType: { Normal: 0 },
    FontWeight: { Medium: 0 }, HorizontalAlign: { Start: 0 }, Color: { Transparent: 'transparent' },
    StudyColors: { forest: 'selected', muted: 'muted', ink: 'ink' } });
  vm.runInContext(stripTypeScriptTypes(clean(presentation) + '\n' + clean(code) + '\nglobalThis.Screen = TasksScreen;', { mode: 'transform' }), context);
  let filter = initialFilter, currentTasks = tasks;
  const instance = new context.Screen(undefined, { tasks, taskFilter: filter,
    onSelectFilter(value) { selected.push(value); filter = value; update(); } });
  function update(nextTasks = currentTasks) { currentTasks = nextTasks; instance.updateStateVars({ tasks: nextTasks, taskFilter: filter }); }
  instance.initialRender();
  return { update, selected, get count() { return countText; }, get ids() { return rendered; },
    click(label) { buttons.get(label).click(); }, search(value) { searchChange(value); },
    selectedLabel() { return [...buttons.values()].find(button => button.background === 'selected')?.label; },
    clearEnabled() { return [...children.values()].find(child => child.params.label === '清空全部作业').params.isEnabled; } };
}
const task = (id, status = 'pending', source = '') => ({ id, title: id, course: '课程', deadline: '未设置截止时间', status, done: status === 'completed', source });
const options = { skip: !code && 'Build HarmonyOS first' };

test('imported and manually added homework refresh the visible rows and pending count', options, () => {
  const ui = screen([task('原有作业')]);
  assert.equal(ui.count, '1 项待完成');
  ui.update([task('原有作业'), task('导入作业', 'pending', 'chaoxing')]);
  assert.equal(ui.count, '2 项待完成');
  assert.deepEqual(ui.ids, ['原有作业', '导入作业']);
  ui.update([task('原有作业'), task('导入作业', 'pending', 'chaoxing'), task('手动作业')]);
  assert.equal(ui.count, '3 项待完成');
  assert.equal(ui.ids.length, 3);
});

test('all four filters update selection and displayed rows through the parent callback', options, () => {
  const ui = screen([task('待做'), task('待评分', 'awaiting_review'), task('完成', 'completed')]);
  for (const [label, ids] of [['全部', ['待做', '待评分', '完成']], ['待批阅', ['待评分']], ['已完成', ['完成']], ['未完成', ['待做']]]) {
    ui.click(label); assert.equal(ui.selectedLabel(), label); assert.deepEqual(ui.ids, ids);
  }
  assert.deepEqual(ui.selected, [0, 2, 3, 1]);
});

test('deleting all homework clears count/list immediately and adding afterwards works without restart', options, () => {
  const ui = screen([task('旧作业')]);
  ui.update([]);
  assert.equal(ui.count, '0 项待完成'); assert.deepEqual(ui.ids, []); assert.equal(ui.clearEnabled(), false);
  ui.update([task('新增作业')]);
  assert.equal(ui.count, '1 项待完成'); assert.deepEqual(ui.ids, ['新增作业']); assert.equal(ui.clearEnabled(), true);
  ui.search('没有匹配'); assert.deepEqual(ui.ids, []);
  ui.search('新增'); assert.deepEqual(ui.ids, ['新增作业']);
});
