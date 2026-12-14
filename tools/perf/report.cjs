// build/perf/perf.json -> build/perf/REPORT.md: one table per scenario, eco / balanced / full side by side.
const fs=require('fs'),path=require('path');
const dir=path.resolve(__dirname,'../../build/perf');
const d=JSON.parse(fs.readFileSync(path.join(dir,'perf.json'),'utf8'));
const tiers=['eco','balanced','full'];
const scen=new Set();for(const k of Object.keys(d))if(/^(eco|balanced|full)\./.test(k))scen.add(k.replace(/^[a-z]+\./,''));
const f=x=>x==null?'—':(+x).toFixed(1);
const row=(s,t)=>{const r=d[t+'.'+s];if(!r)return null;const n=r.frame_count||0;
  const slow=r.missed_frame_build_budget_count+r.missed_frame_rasterizer_budget_count;
  return {n,jank:n?(100*(r.missed_frame_build_budget_count||0)/n):0,rjank:n?(100*(r.missed_frame_rasterizer_budget_count||0)/n):0,
    b50:r.average_frame_build_time_millis,b90:r['90th_percentile_frame_build_time_millis'],b99:r['99th_percentile_frame_build_time_millis'],bw:r.worst_frame_build_time_millis,
    r90:r['90th_percentile_frame_rasterizer_time_millis'],r99:r['99th_percentile_frame_rasterizer_time_millis'],rw:r.worst_frame_rasterizer_time_millis,
    rss:(d.rss||{})[t+'.'+s],slow};};
let md='# Mihrab native — performance report\n\nBudget 16.7 ms/frame (60 Hz). Build = UI thread, raster = GPU thread. RSS after the scenario.\n\n';
md+='| scenario | tier | frames | build avg | build p90 | build p99 | build worst | raster p90 | raster p99 | raster worst | build>budget % | raster>budget % | RSS MB |\n|---|---|---|---|---|---|---|---|---|---|---|---|---|\n';
const flags=[];
for(const s of scen)for(const t of tiers){const r=row(s,t);if(!r)continue;
  md+=`| ${s} | ${t} | ${r.n} | ${f(r.b50)} | ${f(r.b90)} | ${f(r.b99)} | ${f(r.bw)} | ${f(r.r90)} | ${f(r.r99)} | ${f(r.rw)} | ${f(r.jank)} | ${f(r.rjank)} | ${r.rss?f(r.rss/1048576):'—'} |\n`;
  if(r.b90>16.7||r.r90>16.7||r.jank>10||r.rjank>10)flags.push(`- **${s} / ${t}**: build p90 ${f(r.b90)} ms, raster p90 ${f(r.r90)} ms, ${f(r.jank+r.rjank)}% frames over budget`);}
md+='\n## Hot spots (p90 over budget or >10% janky frames)\n\n'+(flags.join('\n')||'None.')+'\n';
fs.writeFileSync(path.join(dir,'REPORT.md'),md);console.log(md);
