const fs=require('node:fs');const path=require('node:path');
const frontend=path.resolve(__dirname,'..');
const shared=path.resolve(__dirname,'../../../../frontend/node_modules');
const local=path.join(frontend,'node_modules');
if(!fs.existsSync(local)){if(!fs.existsSync(shared))throw new Error('Install dependencies in the frontend worktree first');fs.symlinkSync(shared,local,'junction')}
console.log('Preview dependencies available:',fs.existsSync(path.join(local,'vite/package.json')));
