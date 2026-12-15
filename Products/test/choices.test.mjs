// Run from Products/: node --test "test/*.test.mjs"
import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  sizeGroup, choiceGroupsOf, buildChoiceGroup, withGroups, hoursToMap, hoursRows,
  copyGroupsToSection, formGroup, pricingOf,
} from '../js/lib/choices.js';

const wings = [
  { name: '10 pcs · 2–3 flavors', price: 350 },
  { name: '15 pcs · 3–4 flavors', price: 525 },
  { name: '20 pcs · 4–6 flavors', price: 700 },
  { name: '30 pcs · 7–9 flavors', price: 1050 },
  { name: '50 pcs · 9–15 flavors', price: 1750 },
];

test('sizeGroup: keeps any number of sizes with their prices', () => {
  assert.deepEqual(sizeGroup(wings), { name: 'Size', min: 1, max: 1, options: wings });
});

test('sizeGroup: fewer than two sizes is no size group', () => {
  assert.equal(sizeGroup([]), null);
  assert.equal(sizeGroup([{ name: 'Solo', price: 99 }]), null);
});

test('sizeGroup: every size needs a name and a whole price', () => {
  assert.throws(() => sizeGroup([{ name: '', price: 1 }, { name: 'B', price: 2 }]),
    { message: 'Give every size a name and a price.' });
  assert.throws(() => sizeGroup([{ name: 'A', price: 1.5 }, { name: 'B', price: 2 }]),
    { message: 'Give every size a name and a price.' });
  assert.throws(() => sizeGroup([{ name: 'A', price: -1 }, { name: 'B', price: 2 }]),
    { message: 'Give every size a name and a price.' });
});

test('choiceGroupsOf: everything but Size', () => {
  const item = { optionGroups: [{ name: 'Size', options: [] }, { name: 'Sugar', options: [] }] };
  assert.deepEqual(choiceGroupsOf(item).map((g) => g.name), ['Sugar']);
  assert.deepEqual(choiceGroupsOf({}), []);
});

test('buildChoiceGroup: the three modes', () => {
  const options = [{ name: '0%', price: 0 }, { name: '50%', price: 0 }, { name: '100%', price: 0 }];
  assert.deepEqual(
    buildChoiceGroup({ name: 'Sugar', mode: 'required', options, defaultName: '50%' }),
    { name: 'Sugar', min: 1, max: 1, options: [
      { name: '0%', price: 0 }, { name: '50%', price: 0, default: true }, { name: '100%', price: 0 }] },
  );
  assert.deepEqual(
    buildChoiceGroup({ name: 'Ice', mode: 'optional', options: options.slice(0, 2) }),
    { name: 'Ice', min: 0, max: 1, options: options.slice(0, 2) },
  );
  const many = buildChoiceGroup({ name: 'Extras', mode: 'many', max: 9, options, defaultName: '0%' });
  assert.equal(many.min, 0);
  assert.equal(many.max, 3); // no more than there are options
  assert.equal(many.options.some((o) => o.default), false); // no default when picking several
});

test('buildChoiceGroup: refuses what the app could not show', () => {
  const ok = [{ name: 'A', price: 0 }];
  assert.throws(() => buildChoiceGroup({ name: ' ', mode: 'optional', options: ok }),
    { message: 'Give the choice group a name, like Sugar.' });
  assert.throws(() => buildChoiceGroup({ name: 'Size', mode: 'optional', options: ok }),
    { message: 'Sizes have their own list above. Pick another name.' });
  assert.throws(() => buildChoiceGroup({ name: 'Ice', mode: 'optional', options: [] }),
    { message: 'Ice: add at least one choice.' });
  assert.throws(() => buildChoiceGroup({ name: 'Ice', mode: 'optional', options: [ok[0], ok[0]] }),
    { message: 'Ice: each choice needs its own name.' });
  assert.throws(() => buildChoiceGroup({ name: 'Ice', mode: 'optional', options: [{ name: 'A', price: -5 }] }),
    { message: 'Ice: extra prices are whole pesos, 0 or more.' });
  assert.throws(() => buildChoiceGroup({ name: 'Ice', mode: 'optional', options: [{ name: '', price: 0 }] }),
    { message: 'Ice: each choice needs its own name.' });
});

test('withGroups: Size first, then the choice groups, at most 8', () => {
  const size = { name: 'Size', min: 1, max: 1, options: wings };
  const sugar = { name: 'Sugar', min: 0, max: 1, options: [{ name: '0%', price: 0 }] };
  assert.deepEqual(withGroups({ optionGroups: [sugar, size] }, [sugar]), [size, sugar]);
  assert.deepEqual(withGroups({}, [sugar]), [sugar]);
  const eight = Array.from({ length: 8 }, (_, i) => ({ ...sugar, name: `G${i}` }));
  assert.throws(() => withGroups({ optionGroups: [size] }, eight),
    { message: 'A product can have at most 8 option groups.' });
});

test('hoursToMap: open days only, closing after opening', () => {
  const rows = hoursRows({ mon: { open: '08:00', close: '21:00' } });
  assert.equal(rows.length, 7);
  assert.deepEqual(rows[0], { day: 'mon', open: '08:00', close: '21:00', closed: false });
  assert.equal(rows[1].closed, true);
  assert.deepEqual(hoursToMap(rows), { mon: { open: '08:00', close: '21:00' } });
  assert.throws(() => hoursToMap([{ day: 'tue', open: '21:00', close: '08:00', closed: false }]),
    { message: 'Tue: closing must be after opening.' });
  // The app's hours end the same day, so midnight is 11:59 PM.
  assert.throws(() => hoursToMap([{ day: 'thu', open: '16:00', close: '00:00', closed: false }]),
    { message: 'Thu: to close at midnight, use 11:59 PM.' });
  assert.throws(() => hoursToMap([{ day: 'wed', open: '', close: '08:00', closed: false }]),
    { message: 'Wed: enter an opening and a closing time.' });
  assert.deepEqual(hoursToMap(hoursRows(undefined)), {});
});

test('copyGroupsToSection: each product in the section keeps its own sizes', () => {
  const sugar = { name: 'Sugar', min: 0, max: 1, options: [{ name: '0%', price: 0 }] };
  const size = { name: 'Size', min: 1, max: 1, options: wings };
  const items = [
    { id: 'a', section: 'Premium', optionGroups: [size] },
    { id: 'b', section: 'Premium' },
    { id: 'c', section: 'Rice Meals' },
  ];
  assert.deepEqual(copyGroupsToSection(items, 'Premium', [sugar]), [
    { id: 'a', optionGroups: [size, sugar] },
    { id: 'b', optionGroups: [sugar] },
  ]);
});

test('copyGroupsToSection: leaves out the product being edited (its own Save covers it)', () => {
  const sugar = { name: 'Sugar', min: 0, max: 1, options: [{ name: '0%', price: 0 }] };
  const items = [{ id: 'a', section: 'Premium' }, { id: 'b', section: 'Premium' }];
  assert.deepEqual(copyGroupsToSection(items, 'Premium', [sugar], 'a'), [
    { id: 'b', optionGroups: [sugar] },
  ]);
});

test('buildChoiceGroup: a default picked before the choice was named is kept', () => {
  // The radio is ticked while the name is still blank; the name comes after.
  const g = buildChoiceGroup({
    name: 'Sugar', mode: 'required', defaultIndex: 1,
    options: [{ name: '0%', price: 0 }, { name: '50%', price: 0 }],
  });
  assert.deepEqual(g.options, [{ name: '0%', price: 0 }, { name: '50%', price: 0, default: true }]);
});

test('formGroup: a saved group as the form edits it, default by position', () => {
  assert.deepEqual(
    formGroup({ name: 'Sugar', min: 1, max: 1, options: [{ name: '0%', price: 0 }, { name: '50%', price: 0, default: true }] }),
    { name: 'Sugar', mode: 'required', max: 1, options: [{ name: '0%', price: 0 }, { name: '50%', price: 0 }], defaultIndex: 1 },
  );
  assert.equal(formGroup({ name: 'Ice', min: 0, max: 1, options: [{ name: 'Less', price: 0 }] }).mode, 'optional');
  assert.equal(formGroup({ name: 'Extras', min: 0, max: 3, options: wings.slice(0, 3) }).mode, 'many');
});

test('formGroup: "pick 1 to 3" opens and saves as pick 1 to 3', () => {
  const saved = { name: 'Flavors', min: 1, max: 3, options: wings.slice(0, 3) };
  const form = formGroup(saved);
  assert.equal(form.mode, 'some');
  assert.deepEqual(buildChoiceGroup(form), saved);
});

test('pricingOf: one size opens as One price, at what the customer pays', () => {
  assert.deepEqual(
    pricingOf({ price: 80, optionGroups: [{ name: 'Size', options: [{ name: 'Regular', price: 85 }] }] }),
    { mode: 'one', price: 85, sizes: [] },
  );
  assert.deepEqual(
    pricingOf({ price: 350, optionGroups: [{ name: 'Size', options: wings.slice(0, 2) }] }),
    { mode: 'sizes', price: '', sizes: wings.slice(0, 2) },
  );
  assert.deepEqual(pricingOf({ price: 65 }), { mode: 'one', price: 65, sizes: [] });
  assert.deepEqual(pricingOf(null), { mode: 'one', price: '', sizes: [] });
});
