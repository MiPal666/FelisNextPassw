// Run on a machine with Node.js: node tests/test_filter.js
const fs = require('fs');
const assert = require('assert');
const vm = require('vm');
const js = fs.readFileSync(require('path').join(__dirname, '../folders.js'), 'utf8');
const ctx = {};
vm.runInNewContext(js, ctx);
const data = [
 {row:0,label:'AdGuard',username:'admin',url:'https://one.example',favorite:true},
 {row:1,label:'GitHub',username:'developer',url:'https://two.example',favorite:false},
 {row:2,label:'Zabbix',username:'admin',url:'',favorite:true}
];
const rows = (query, fav, desc) => Array.from(ctx.filtered(data,query,fav,desc), r=>r.row);
assert.deepStrictEqual(rows('',false,false), [0,1,2]);
assert.deepStrictEqual(rows('',false,true), [2,1,0]);
assert.deepStrictEqual(rows('ADMIN',false,false), [0,2]);
assert.deepStrictEqual(rows('two.example',false,false), [1]);
assert.deepStrictEqual(rows('Git',true,false), []);
assert.deepStrictEqual(rows('admin',true,true), [2,0]);
assert.deepStrictEqual(rows('missing',false,false), []);
assert.deepStrictEqual(rows('',true,false), [0,2]);
assert.deepStrictEqual(data.map(r=>r.row), [0,1,2]);
console.log('FILTER_TESTS_OK (9 checks)');
