const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const folder = path.resolve(__dirname, '../../../assets/webview/kupao_forest');
const source = fs.readFileSync(path.join(folder,'index.html'),'utf8').split('<script>')[1].split('</script>')[0];

function game(width, height, grant=true) {
  const listeners = {}, posts = [];
  const cv = {style:{},getContext:()=>({}),getBoundingClientRect:()=>({left:0,top:0,width,height}),
    addEventListener(name,fn){(listeners[name]??=[]).push(fn);}};
  const channel = {postMessage(msg){const data=JSON.parse(msg);
    if(grant && data.type==='requestRun') window.AcquireKupao.authorize([['test','测试']]);
    else posts.push(data);}};
  const window = {innerWidth:width,innerHeight:height,addEventListener(){},AcquireKupaoChannel:channel};
  const env = vm.createContext({document:{getElementById:()=>cv,addEventListener(){}},window,
    Image:class{},location:{search:''},performance,URLSearchParams,requestAnimationFrame(){},setTimeout(){},AcquireKupaoChannel:channel});
  const run = code => vm.runInContext(code,env);
  run(source);
  function point(x,y,event='pointerdown'){
    const scale=Math.min(width/430,height/932);
    for(const fn of listeners[event]) fn({clientX:width/2+(x-215)*scale,clientY:height/2+(y-466)*scale});
  }
  return {run,point,posts,window};
}

for(const [w,h] of [[320,600],[390,844],[412,980]]){
  test('portrait input, gates, jump and settlement '+w,()=>{
    const {point,posts,run,window}=game(w,h);
    for (const file of Object.values(run('SRC'))) assert.ok(fs.existsSync(path.join(folder,file)),file);
    point(325,390);point(320,489);point(317,551);point(215,636);
    const g=window.G;
    assert.equal(run('sceneIdx()'),2);
    assert.equal(run('DIFF.k'),'hard');
    assert.ok(g.gates.every(g=>g.set.toCn));
    point(215,880);run('update(.04)');assert.equal(g.t,0);assert.equal(g.restTime,.04);
    point(212,488);assert.equal(g.state,'run');
    for(let i=0;i<36;i++){
      const gate=g.gates.find(g=>!g.dead);
      assert.equal(gate.set.opts[gate.set.correct],gate.set.cn);
      assert.notEqual(gate.block,gate.set.correct);
      const pos=run('gpos('+gate.set.correct+','+gate.z+')');
      point(pos.x,pos.y-8);
      assert.equal(g.heroLane,gate.set.correct);
      run('while(G.layer==='+i+' && G.hearts>0) update(.025)');
      assert.equal(g.layer,i+1);
      assert.equal(run('sceneIdx()'),(2+Math.floor((i+1)/3))%3);
      if(i===0){
        const x=run('LANES[G.heroLane]');
        // Time the jump as the star approaches, independently of the pace.
        run('while(G.gems[0].z > .065 + G.speed * .35) update(.025)');
        point(x,790);point(x,710,'pointermove');
        assert.ok(g.jump>0);
        const score=g.score;
        run('for(let k=0;k<22;k++)update(.025)');
        assert.equal(g.score,score+50);assert.equal(g.anim.k,'eat');
      }
    }
    for(let i=3;i>0;i--){
      g.heroLane=(g.gates.find(g=>!g.dead).set.correct+1)%4;
      run('while(G.hearts==='+i+') update(.025)');
    }
    run('for(let k=0;k<50;k++){update(.03);window.AcquireKupao.tick()}');
    assert.equal(g.state,'over');
    assert.equal(posts.length,1);assert.equal(posts[0].layer,36);
    point(215,568);assert.equal(window.G.state,'run');assert.equal(window.G.hearts,3);
  });
}

for (const [x, start, step] of [[95, 5, .3], [215, 3.6, .2], [330, 2.7, .2]]) {
  test('correct answers slow the gates and mistakes speed them up: ' + start + 's', () => {
    const {point, run, window} = game(390, 844);
    point(x, 551);
    point(215, 636);
    function answer(correct, expectedSeconds) {
      const g = window.G;
      const before = g.t;
      const lane = g.gates.find(gate => !gate.dead).set.correct;
      g.heroLane = correct ? lane : (lane + 1) % 4;
      run('for(let n=0; n<420 && G.layer===' + g.layer + ' && G.hearts===' + g.hearts + '; n++) update(1/60)');
      assert.ok(Math.abs(g.t - before - expectedSeconds) < .04);
    }
    for (let i = 0; i < 32; i++) answer(true, start + Math.min(i, 5) * step);
    answer(false, start + 5 * step);
    assert.equal(window.G.combo, 0);
    answer(true, start + 3 * step);
    answer(true, start + 4 * step);
    run('G.state="over";startRun()');
    answer(false, start);
    answer(false, start - 2 * step);
    run('jump()');
    answer(true, start - 4 * step);
    answer(true, start - 3 * step);
  });
}

test('one authorization per run and only today’s words as targets',()=>{
  const {point,posts,window,run}=game(390,844,false);
  point(215,636);point(215,636);
  assert.equal(posts.length,1);
  assert.equal(window.G.state,'ready');
  assert.equal(window.AcquireKupao.authorize([]),false);
  point(215,636);
  assert.equal(posts.length,2);
  assert.equal(window.AcquireKupao.authorize([['desk','桌子'],['apple','苹果']]),true);
  assert.equal(window.AcquireKupao.authorize([['bad','错']]),false);
  for(let i=0;i<20;i++){
    const q=run('makeSet()');
    assert.ok(['desk','apple'].includes(q.ans));
    assert.equal(new Set(q.opts).size,4);
  }
  run("G.state='over'");
  point(215,568);
  assert.equal(posts.length,3);
  assert.equal(window.G.state,'over');
});

test('impact tracks the correct lane, pauses, and respects reduced motion without changing scoring',()=>{
  const {run,window}=game(390,844);
  run('startRun();G.combo=2;G.heroLane=G.gates[0].set.correct;resolve(0)');
  const g=window.G;
  assert.equal(g.impact.combo,3);
  assert.equal(g.impact.x,run('LANES[G.heroLane]'));
  const score=g.score,at=g.t;
  run("G.state='paused';update(.2)");
  assert.equal(g.t,at);
  window.AcquireKupao.preferences(true,false);
  assert.equal(g.impact,null);
  assert.equal(g.fx.length,0);
  assert.equal(run('soundEnabled'),false);
  run("G.state='run';G.heroLane=G.gates[1].set.correct;resolve(1)");
  assert.equal(g.impact,null);
  assert.equal(g.layer,2);
  assert.ok(g.score>score);
});
