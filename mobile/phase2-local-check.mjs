import {spawnSync} from 'node:child_process'
const result=spawnSync('flutter',['test','--no-pub','--concurrency=2','test/place_phase2_test.dart','test/topic_phase1_test.dart','test/post_location_tag_test.dart'],{cwd:'mobile',env:{...process.env,'ProgramFiles(x86)':process.env['ProgramFiles(x86)']||'C:\\Program Files (x86)'},shell:true,stdio:'inherit'})
process.exitCode=result.status??1
