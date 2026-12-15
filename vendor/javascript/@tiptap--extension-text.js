// @tiptap/extension-text@3.35.2 downloaded from https://ga.jspm.io/npm:@tiptap/extension-text@3.35.2/dist/index.js

import{Node as e}from"@tiptap/core";const t=e.create({name:`text`,group:`inline`,parseMarkdown:e=>({type:`text`,text:e.text||``}),renderMarkdown:e=>e.text||``});var n=t;export{t as Text,n as default};

