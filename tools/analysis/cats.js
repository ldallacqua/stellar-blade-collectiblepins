const { load } = require(process.argv[2] + '/tools/tables.js');
const items = load('ItemTable');
const re = new RegExp(process.argv[3]);
for (const i of items) {
  const c = i.Category.replace('ESBItemCategory_', '');
  if (re.test(c) && i.SaveType.includes('_Save'))
    console.log(c.padEnd(9), i._row.padEnd(34), i.Name.padEnd(40), i.CategoryTag, (i.Asset2D || '').replace(/^.*\//, ''));
}
