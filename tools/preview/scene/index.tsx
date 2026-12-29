import { useEffect, useRef, type CSSProperties, type ReactNode } from 'react'
import { Bar, Popover, Menu, Stage, Window, type Act } from '../../kit'
import { clock } from '../../kit/clock'
import data from './data.json'
import symbols from './symbols.json'
import './earshot.css'

// Earshot, hanging from the menu bar over a music app. The loop opens on a
// finished sound, starts a new one from the title's own menu, finds the
// headphones, answers ten picks by ear, and lands back on the finished sound.
// Sizes, colors, words and curves are the app's own (Interface/*.swift, and
// data.json from data.swift, which makes the same picks as PICKS below).

type View = 'home' | 'search' | 'ready' | 'pick'
type S = { view: View; menu: boolean; query: string; pick: number; side: number; track: boolean }
const home: S = { view: 'home', menu: false, query: '', pick: 0, side: 0, track: true }

const ACCENTS = ['rgb(255,122,51)', 'rgb(245,102,184)', 'rgb(107,230,245)', 'rgb(255,230,82)']
const NAMES = ['Bass', 'Warmth', 'Vocals', 'Treble']
const HEIGHT: Record<View, number> = { home: 616, search: 380, ready: 194, pick: 194 }

// One part at a time: the sound so far on one side, a bit more or less on the other. Leaving the target takes two wins,
// with the sides swapped in between. change: the side with the change, by: 1 more, -1 less, fill: how far the part's bar is.
const PICKS = [
  { axis: 0, change: 1, by: 1, choose: 'right', fill: 0 },
  { axis: 0, change: 0, by: 1, choose: 'left', fill: 1 / 3 },
  { axis: 0, change: 1, by: 1, choose: 'either', fill: 2 / 3 },
  { axis: 1, change: 0, by: 1, choose: 'either', fill: 0 },
  { axis: 1, change: 1, by: -1, choose: 'either', fill: 1 / 2 },
  { axis: 2, change: 1, by: -1, choose: 'either', fill: 0 },
  { axis: 2, change: 0, by: 1, choose: 'either', fill: 1 / 2 },
  { axis: 3, change: 0, by: -1, choose: 'left', fill: 0 },
  { axis: 3, change: 1, by: -1, choose: 'right', fill: 1 / 3 },
  { axis: 3, change: 0, by: -1, choose: 'either', fill: 2 / 3 },
] as const
/** How much of slider tick k lies between the target, in the middle, and the value. As in TickSlider.swift. */
const lit = (fraction: number, k: number) => {
  const at = fraction * 10 - 5, tick = k - 5
  return at * tick > 0 ? Math.min(1, Math.max(0, Math.abs(at) - Math.abs(tick) + 1)) : 0
}

const SPEED = 1.25
async function script(a: Act<S>) {
  // Start on the beat, so the seam falls where the bars already are
  await a.wait((1000 - (clock.now() % 1000)) * SPEED)
  a.mark('home')
  await a.wait(2100)
  await a.click({ at: 'title', x: 0.985, y: 0.62 })
  await a.set({ menu: true })
  await a.wait(420)
  a.mark('menu')
  await a.click({ at: 'new', x: 0.86, y: 0.6 })
  await a.set({ menu: false, view: 'search', query: '' })
  await a.wait(560)
  a.mark('type')
  await a.type('query', 'hd 6xx', { interval: 120 })
  await a.wait(380)
  await a.click({ at: 'result', x: 0.62, y: 0.62 })
  await a.set({ view: 'ready' })
  await a.wait(620)
  a.mark('ready')
  await a.click({ at: 'start', x: 0.72, y: 0.62 })
  await a.set({ view: 'pick', pick: 0, side: 0 })
  await a.wait(800)
  a.mark('bass')
  // Listen to the right, back to the left, then keep the right
  const cross = async (side: number) => {
    const go = a.move({ at: side ? 'right' : 'left', x: 0.5, y: 0.3 }, { duration: 520 })
    await a.wait(290) // between two frames, so every recording switches on the same one
    await a.set({ side })
    await go
  }
  await cross(1)
  await a.wait(750)
  await cross(0)
  await a.wait(600)
  await cross(1)
  await a.wait(350)
  for (let i = 0; i < PICKS.length; i++) {
    const c = PICKS[i].choose
    if (i > 0) {
      const side = c === 'right' ? 1 : 0
      const go = a.move({ at: c, x: c === 'either' ? 0.86 : 0.7, y: c === 'either' ? 0.72 : 0.86 })
      if (side) { await a.wait(260); await a.set({ side }) }
      await go
      await a.wait(c === 'either' ? 220 : 320)
    }
    await a.click({ at: c, x: c === 'either' ? 0.86 : 0.7, y: c === 'either' ? 0.72 : 0.86 })
    if (i === PICKS.length - 1) break
    await a.set({ pick: i + 1, side: 0 })
    a.mark(`pick${i + 1}`)
    await a.wait(400)
  }
  await a.set({ view: 'home' })
  a.mark('done')
  await a.wait(600)
  await a.set({ query: '', pick: 0, side: 0 })
  await a.move('rest')
  await a.wait(500)
}

function Sym({ name, className }: { name: keyof typeof symbols; className?: string }) {
  const s = symbols[name]
  return <span className={`es-sym${className ? ` ${className}` : ''}`} style={{ width: s.w, height: s.h, ['--m' as string]: `url(${s.src})` }} />
}

// A steady song: every part repeats on a whole number of beats, so the loop's
// seam falls where the bars already are.
const BEAT = 500
const wave = (t: number, beats: number, phase: number) => 0.5 + 0.5 * Math.sin((t / (BEAT * beats)) * Math.PI * 2 + phase)
function level(i: number, t: number, tilt = 0) {
  const kick = Math.exp(-((t % BEAT) / 170))
  const low = Math.max(0, 1 - i / 4)
  const body = 0.5 + 0.12 * Math.cos(i * 0.7) - i * 0.006
  const move = 0.13 * wave(t, 2, i * 1.9) + 0.1 * wave(t, 1, i * 2.7) - 0.1
  return Math.min(1, Math.max(0.12, body + move + low * kick * 0.3 + tilt))
}
/** How far this option lifts or lowers bar i, for the part of the sound it changes. */
function shape(axis: number, more: number, i: number) {
  const center = [0.5, 4, 10, 13][axis], width = [2.6, 2, 2, 2.2][axis]
  return more * 0.2 * Math.exp(-(((i - center) / width) ** 2))
}

function Bars({ n = 15, h, w = 5, color, active = true, axis = 0, more = 0, pick }: { n?: number; h: number; w?: number; color: string; active?: boolean; axis?: number; more?: number; pick?: number[] }) {
  const ref = useRef<HTMLDivElement>(null)
  const on = useRef(active ? 1 : 0)
  useEffect(() => {
    let id = 0, last = clock.now()
    const draw = () => {
      const now = clock.now(), el = ref.current
      const step = (now - last) / 130; last = now
      on.current = active ? Math.min(1, on.current + step) : Math.max(0, on.current - step)
      if (el) for (let i = 0; i < n; i++) {
        const b = pick ? pick[i] : i < 15 ? i : n - 1 - i
        const k = w + (Math.max(w, level(b, now, shape(axis, more, b)) * h) - w) * on.current
        const c = el.children[i] as HTMLElement
        c.style.height = `${k.toFixed(2)}px`
        c.style.opacity = String(0.35 + 0.65 * on.current)
      }
      id = clock.raf(draw)
    }
    id = clock.raf(draw)
    return () => clock.cancelRaf(id)
  }, [active, n, h, w, axis, more, pick])
  return (
    <div ref={ref} className="es-bars" style={{ height: h }} data-snap>
      {Array.from({ length: n }, (_, i) => <i key={i} style={{ width: w, height: active ? level(i % 15, 0) * h : w, borderRadius: w / 2, background: color }} />)}
    </div>
  )
}

function Box({ children, color = '#fff', filled, target, style }: { children: ReactNode; color?: string; filled?: boolean; target?: string; style?: CSSProperties }) {
  return <div className="es-box" data-target={target} data-filled={filled || undefined} style={{ ['--c' as string]: color, ...style }}>{children}</div>
}

const X = (f: number) => (Math.log(f / 20) / Math.log(1000)) * 100
const W = 372, H = 146
const path = (v: number[]) => {
  let d = '', pen = false
  v.forEach((db, i) => {
    if (Math.abs(db) >= 15) { pen = false; return }
    d += `${pen ? 'L' : 'M'}${((i / (v.length - 1)) * W).toFixed(2)} ${(((15 - db) / 30) * H).toFixed(2)}`
    pen = true
  })
  return d
}

function Home() {
  return (
    <>
      <div className="es-head"><span className="es-title" data-target="title">{data.name}<Sym name="title" /></span><Sym name="more" className="es-end" /></div>
      <div className="es-out"><span>On</span> Scarlett Solo USB<Sym name="out" /></div>
      <div className="es-graph">
        <div className="es-keys">
          <span><svg width="20" height="10"><defs><linearGradient id="es-k" gradientUnits="userSpaceOnUse" x1="0" x2="20">{[95, 200, 3000, 7000].map((f, i) => <stop key={f} offset={`${X(f)}%`} stopColor={ACCENTS[i]} />)}</linearGradient></defs><path d="M1.5 5H18.5" stroke="url(#es-k)" strokeWidth="3" strokeLinecap="round" /></svg>You</span>
          <span><svg width="20" height="10"><path d="M1 5H19" stroke="#808080" strokeWidth="2" strokeLinecap="round" /></svg>Stock</span>
          <span><svg width="20" height="10"><path d="M1 5H19" stroke="#fff" strokeWidth="1.5" strokeLinecap="round" strokeDasharray="0.5 4.5" /></svg>Harman</span>
        </div>
        <svg className="es-curve" width={W} height={H} viewBox={`0 0 ${W} ${H}`} fill="none" strokeLinejoin="round">
          <defs><linearGradient id="es-g" gradientUnits="userSpaceOnUse" x1="0" x2={W}>{[95, 200, 3000, 7000].map((f, i) => <stop key={f} offset={`${X(f)}%`} stopColor={ACCENTS[i]} />)}</linearGradient>
            <linearGradient id="es-f" gradientUnits="userSpaceOnUse" x1="0" x2={W}><stop offset={`${X(5000)}%`} stopColor="#fff" /><stop offset={`${X(14000)}%`} stopColor="#fff" stopOpacity="0" /></linearGradient></defs>
          <path d={`M0 ${H / 2}H${W}`} stroke="#2e2e2e" />
          <path d={path(data.stock)} stroke="#808080" strokeWidth="2" />
          <path d={path(data.heard)} stroke="url(#es-g)" strokeWidth="3" strokeLinecap="round" />
          <path d={path(data.reference)} stroke="url(#es-f)" strokeWidth="1.5" strokeLinecap="round" strokeDasharray="0.5 4.5" />
        </svg>
        <div className="es-hz"><span>20 Hz</span><span style={{ left: `${X(200)}%` }}>200</span><span style={{ left: `${X(2000)}%` }}>2k</span><span>20k</span></div>
      </div>
      <div className="es-switch"><span className="es-seg" data-on><Mini />My picks</span><span className="es-seg">Harman<Sym name="seg" className="es-segend" /></span></div>
      <div className="es-sliders">
        {NAMES.map((n, i) => (
          <div key={n} style={{ color: ACCENTS[i] }}>
            <div className="es-ticks">{Array.from({ length: 11 }, (_, k) => <i key={k} data-target-tick={k === 5 || undefined} style={{ opacity: k === 5 ? 1 : 0.24 + 0.76 * lit(data.fractions[i], k) }} />)}</div>
            {n}
          </div>
        ))}
      </div>
    </>
  )
}
const MINI = [1, 5, 9, 12]
const Mini = () => <span className="es-mini"><Bars n={4} h={13} w={2.5} color="#000" pick={MINI} /></span>

type Q = keyof typeof data.searches
function Search({ query, hold }: { query: string; hold: boolean }) {
  // Leaving, keep the last results until the page has gone
  const last = useRef(query)
  if (!hold) last.current = query
  const q = last.current, rows = q ? data.searches[q as Q] ?? [] : []
  return (
    <>
      <div className="es-head es-field"><Sym name="search" /><span className="es-query" data-typing>{q || <em>Search headphones</em>}<b key={q} data-empty={!q || undefined} /></span><Sym name="close" className="es-end" /></div>
      <div className="es-rows" data-typing>
        {rows.map((r, i) => <div key={r[0]} className="es-row" data-typing data-on={i === 0 || undefined} data-target={i === 0 ? 'result' : undefined}><span>{r[0]}</span><small>{r[1]}</small></div>)}
        {!q && <div className="es-count">{data.count.toLocaleString('en-US')} headphones and earphones</div>}
      </div>
      <Box style={{ marginTop: 'auto' }}>Mine isn’t listed</Box>
    </>
  )
}

function Ready() {
  return (
    <>
      <div className="es-head"><span className="es-title">Pick the side you like</span><Sym name="back" className="es-end" /></div>
      <div className="es-out" style={{ marginTop: 6 }}><span>{data.name} on</span> Scarlett Solo USB<Sym name="out" /></div>
      <div className="es-mid"><Bars n={30} h={40} color={ACCENTS[0]} /></div>
      <div className="es-foot"><Box color={ACCENTS[0]} filled target="start">Start</Box><Box>Target: Harman</Box></div>
    </>
  )
}

function Pick({ i, side, live }: { i: number; side: number; live: boolean }) {
  const p = PICKS[i], color = ACCENTS[p.axis]
  // Leaving, a page keeps the side that was playing when it was picked
  const held = useRef(0)
  if (live) held.current = side
  const at = live ? side : held.current
  const option = (s: number) => (
    <div className="es-option" data-target={live ? (s ? 'right' : 'left') : undefined}>
      <div className="es-inset"><Bars h={62} color={color} active={at === s} axis={p.axis} more={s === p.change ? p.by : 0} /></div>
      <Box color={color} filled={at === s}>{s ? '→' : '←'}</Box>
    </div>
  )
  return (
    <>
      <div className="es-head">
        <span className="es-title" style={{ color }}>{NAMES[p.axis]}</span>
        <span className="es-parts">{ACCENTS.map((c, k) => <i key={c} style={{ color: c }} data-on={k === p.axis || undefined}><b style={{ width: `${(k < p.axis ? 1 : k === p.axis ? p.fill : 0) * 100}%` }} /></i>)}</span>
        <Sym name="undo" className="es-end" />
      </div>
      <div className="es-foot es-options">{option(0)}<Box target={live ? 'either' : undefined} style={{ flex: '0 0 76px' }}>Either</Box>{option(1)}</div>
    </>
  )
}

const ALBUMS = [['#f6b26b', '#d9573f'], ['#7fb3d5', '#34537a'], ['#d8a7ca', '#7d4f86'], ['#a9c9a4', '#47705a'], ['#f2d28b', '#b9803a'], ['#9fa8da', '#4a4f8c']]
const Art = ({ i, size }: { i: number; size: number }) => <span className="es-art" style={{ width: size, height: size, background: `radial-gradient(circle at ${30 + i * 9}% 28%, ${ALBUMS[i][0]}, ${ALBUMS[i][1]} 78%)` }} />

/** The song you know well: a quiet music app behind, all of it filler. */
function Music() {
  return (
    <Window className="es-music" sidebar={<div className="es-side">{[52, 70, 44, 62, 78, 50, 66].map((w, i) => <Bar key={i} w={w} h={7} tone={i === 1 ? 5 : 3} />)}</div>} sidebarWidth={132}>
      <div className="es-album"><Art i={0} size={92} /><div><Bar w={128} h={10} tone={5} /><Bar w={84} h={7} tone={3} /><Bar w={60} h={7} tone={2} /></div></div>
      <div className="es-tracks">
        {[96, 132, 74, 118, 88, 142, 104, 80].map((w, i) => (
          <div key={i} data-on={i === 1 || undefined}>
            <span className="es-no">{i === 1 ? <Bars n={3} h={11} w={2.5} color="#ff7a33" pick={[1, 6, 11]} /> : <Bar w={7} h={7} tone={2} />}</span>
            <Bar w={w} h={7} tone={i === 1 ? 5 : 3} /><span style={{ flex: 1 }} /><Bar w={22} h={6} tone={2} />
          </div>
        ))}
      </div>
    </Window>
  )
}

const Page = ({ show, h, children }: { show: boolean; h: number; children: ReactNode }) => <div className="es-page" data-show={show || undefined} style={{ height: h }}>{children}</div>

export default function EarshotDemo() {
  return (
    <Stage width={640} height={456} initial={home} poster={home} script={script} theme="light" speed={SPEED} className="es-stage" cursor={{ at: 'rest', idle: false }}>
      {(s) => (
        <div className="es-desk">
          <div className="es-menubar">
            <span><Bar w={38} h={7} tone={5} /><Bar w={24} h={6} tone={4} /><Bar w={28} h={6} tone={4} /><Bar w={24} h={6} tone={4} /><Bar w={34} h={6} tone={4} /></span>
            <span className="es-status"><svg width="13" height="13" viewBox="227 227 570 570"><path fill="currentColor" d="M227 512V417H322V512ZM322 512V702H417V512ZM417 512V227H512V512ZM512 512V797H607V512ZM607 512V322H702V512ZM702 512V607H797V512Z" /></svg></span>
            <span className="es-right"><Bar w={15} h={9} r={3} tone={4} /><Bar w={15} h={9} r={3} tone={4} /><Bar w={62} h={7} tone={5} /></span>
          </div>
          <Music />
          <span className="es-rest" data-target="rest" />
          <div className="es-pop" style={{ height: HEIGHT[s.view] }}>
            <svg className="es-arrow" width="40" height="11" viewBox="-20 0 40 11"><path d="M-18 10.5C-14.6 10.5 -12.7 10.2 -11.2 8.700L-3.300 0.800C-1.500 -0.270 1.500 -0.270 3.300 0.800L11.200 8.700C12.700 10.200 14.600 10.500 18 10.500V11H-18Z" fill="#000" /></svg>
            <div className="es-clip">
              <Page show={s.view === 'home'} h={616}><Home /></Page>
              <Page show={s.view === 'search'} h={380}><Search query={s.query} hold={s.view !== 'search'} /></Page>
              <Page show={s.view === 'ready'} h={194}><Ready /></Page>
              {PICKS.map((_, i) => <Page key={i} show={s.view === 'pick' && s.pick === i} h={194}><Pick i={i} side={s.side} live={s.view === 'pick' && s.pick === i} /></Page>)}
            </div>
            <Popover show={s.menu} className="es-menu" origin="top left" style={{ left: 12, top: 46 }}>
              <Menu items={[<><Sym name="check" />{data.name}</>, <><i />No EQ here</>]} />
              <hr />
              <Menu items={[<><i />New headphones…</>]} targets={['new']} />
            </Popover>
          </div>
        </div>
      )}
    </Stage>
  )
}
