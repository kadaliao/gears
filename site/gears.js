// 齿轮：整组只有一个量，节圆上走过的距离 travel。每个齿轮的转角 = 方向 × travel ÷ 半径，
// 所以齿数不同的齿轮转得快慢不同，但永远咬合。
const still = matchMedia('(prefers-reduced-motion: reduce)').matches;

for (const svg of document.querySelectorAll('.train')) {
  const parts = [...svg.querySelectorAll('.turn')].map((el) => ({
    el,
    at: el.dataset.at,
    phase: +el.dataset.phase,
    rate: ((+el.dataset.dir * 2) / +el.dataset.n) * (180 / Math.PI),
  }));
  let travel = 0;
  let speed = 0; // 每毫秒走多远
  let frame = 0;
  let last = 0;

  const draw = () => {
    for (const p of parts) p.el.setAttribute('transform', `translate(${p.at}) rotate(${(p.phase + travel * p.rate).toFixed(3)})`);
  };
  const coast = (now) => {
    const dt = Math.min(now - last, 40);
    last = now;
    travel += speed * dt;
    speed *= Math.exp(-dt / 650);
    draw();
    frame = Math.abs(speed) > 0.0006 ? requestAnimationFrame(coast) : 0;
  };
  const release = () => {
    if (still || frame) return;
    last = performance.now();
    frame = requestAnimationFrame(coast);
  };

  // 打开页面时，像刚被人推了一把，慢慢停下
  if (!still && svg.getClientRects().length) {
    speed = 0.06;
    release();
  }

  let held = null;
  const angleAt = (e, g) => {
    const m = svg.getScreenCTM();
    return Math.atan2((e.clientY - m.f) / m.d - g.y, (e.clientX - m.e) / m.a - g.x);
  };
  svg.addEventListener('pointerdown', (e) => {
    const a = e.target.closest('.gear');
    if (!a || e.button) return;
    const g = { x: +a.dataset.x, y: +a.dataset.y, r: +a.dataset.r, dir: +a.dataset.dir };
    held = { g, angle: angleAt(e, g), x: e.clientX, y: e.clientY, moved: false, t: e.timeStamp };
  });
  addEventListener('pointermove', (e) => {
    if (!held) return;
    if (!held.moved) {
      if (Math.hypot(e.clientX - held.x, e.clientY - held.y) < 5) return;
      held.moved = true;
      svg.classList.add('held');
      cancelAnimationFrame(frame);
      frame = 0;
      speed = 0;
      held.angle = angleAt(e, held.g);
      held.t = e.timeStamp;
      return;
    }
    const angle = angleAt(e, held.g);
    const turn = Math.atan2(Math.sin(angle - held.angle), Math.cos(angle - held.angle));
    const step = turn * held.g.r * held.g.dir;
    travel += step;
    const dt = Math.max(e.timeStamp - held.t, 1);
    speed = speed * 0.6 + (step / dt) * 0.4;
    held.angle = angle;
    held.t = e.timeStamp;
    draw();
  });
  const drop = (e) => {
    if (!held) return;
    const { moved, t } = held;
    held = null;
    svg.classList.remove('held');
    if (!moved) return;
    // 拖完松手不算点击
    const swallow = (c) => { c.preventDefault(); c.stopPropagation(); };
    addEventListener('click', swallow, { capture: true, once: true });
    setTimeout(() => removeEventListener('click', swallow, true), 0);
    if (e.timeStamp - t > 80) speed = 0;
    speed = Math.max(-0.25, Math.min(0.25, speed));
    release();
  };
  addEventListener('pointerup', drop);
  addEventListener('pointercancel', drop);
  svg.addEventListener('dragstart', (e) => e.preventDefault());

  // 铭牌
  const plate = document.querySelector('[data-plate]');
  if (plate) {
    const [title, line] = plate.children;
    const rest = [title.textContent, line.textContent];
    const show = (a) => {
      plate.classList.toggle('named', !!a);
      title.textContent = a ? a.dataset.name : rest[0];
      line.textContent = a ? a.dataset.line : rest[1];
    };
    for (const a of svg.querySelectorAll('.gear')) {
      a.addEventListener('pointerenter', (e) => e.pointerType === 'mouse' && !held && show(a));
      a.addEventListener('pointerleave', (e) => e.pointerType === 'mouse' && !held && show(null));
      a.addEventListener('focus', () => a.matches(':focus-visible') && show(a));
      a.addEventListener('blur', () => show(null));
    }
  }
}

for (const b of document.querySelectorAll('[data-copy]')) {
  const label = b.textContent;
  b.addEventListener('click', async () => {
    await navigator.clipboard.writeText(b.dataset.copy);
    b.textContent = b.dataset.done;
    setTimeout(() => { b.textContent = label; }, 1600);
  });
}

for (const a of document.querySelectorAll('[data-lang]')) {
  a.addEventListener('click', () => { try { localStorage.setItem('kada:lang', a.dataset.lang); } catch {} });
}

// 下载按钮给访问者自己的系统；没有对应版本就还是第一个
const ua = navigator.userAgent;
const here = /Android/.test(ua) ? 'android' : /Windows/.test(ua) ? 'windows' : /Linux/.test(ua) ? 'linux' : 'mac';
const gets = [...document.querySelectorAll('.get')];
if (gets.some((g) => g.dataset.platform === here)) for (const g of gets) g.hidden = g.dataset.platform !== here;

// 演示视频滚到眼前才播，离开就停
if (!still && 'IntersectionObserver' in window) {
  const seen = new IntersectionObserver((list) => {
    for (const { target, isIntersecting } of list) isIntersecting ? target.play().catch(() => {}) : target.pause();
  }, { threshold: 0.4 });
  for (const v of document.querySelectorAll('[data-play]')) seen.observe(v);
}
