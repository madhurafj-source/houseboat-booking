// Drawn artwork: the hero scene (its sky follows the time of day) and the placeholder picture for boats without a photo.
(function () {
  function palm(x, y, h, lean, color, scale) {
    const tx = x + lean, ty = y - h;
    let d = `<path d="M${x} ${y} Q${x + lean * 0.2} ${y - h * 0.55} ${tx} ${ty}" stroke="${color}" stroke-width="${9 * scale}" fill="none" stroke-linecap="round"/>`;
    const L = 130 * scale;
    [-165, -135, -105, -75, -45, -15, 15, 165].forEach((deg, i) => {
      const a = deg * Math.PI / 180, len = L * (i % 2 ? 0.85 : 1);
      const ex = tx + Math.cos(a) * len, ey = ty + Math.sin(a) * len * 0.55 + len * 0.38;
      const mx = (tx + ex) / 2, my = (ty + ey) / 2 - len * 0.25;
      d += `<path d="M${tx} ${ty} Q${mx} ${my - 9 * scale} ${ex} ${ey} Q${mx} ${my + 11 * scale} ${tx} ${ty}Z" fill="${color}"/>`;
    });
    return d;
  }

  function boat(night, wood, thatch, wall, light) {
    let w = '';
    for (let i = 0; i < 6; i++) {
      const x = -230 + i * 92;
      w += `<rect x="${x}" y="-80" width="54" height="30" rx="5" fill="${night ? '#ffd27a' : light}" opacity="${night ? 1 : .75}"/>`;
    }
    let ridges = '';
    for (let i = -4; i <= 4; i++) ridges += `<path d="M${i * 66} -${200 - Math.abs(i) * 12} Q${i * 70} -140 ${i * 76} -92" stroke="#7a5420" stroke-opacity=".35" stroke-width="3" fill="none"/>`;
    return `
      <path d="M-300 -34 Q-312 -52 -322 -64 L-296 0 L296 0 L332 -68 Q320 -46 304 -34 Z" fill="${wood}"/>
      <path d="M-298 -30 L302 -30" stroke="${thatch}" stroke-width="4"/>
      <rect x="-262" y="-92" width="524" height="58" fill="${wall}"/>
      ${w}
      <g fill="#5a3b22">${[-262, -170, -78, 14, 106, 198, 256].map((x) => `<rect x="${x}" y="-96" width="6" height="62"/>`).join('')}</g>
      <path d="M-310 -92 Q0 -228 310 -92 Z" fill="${thatch}"/>
      ${ridges}
      <rect x="-310" y="-94" width="620" height="9" rx="3" fill="#6b4a1c"/>
      <path d="M330 -70 L330 -104" stroke="#5a3b22" stroke-width="4"/>
      <path d="M330 -104 L352 -97 L330 -90Z" fill="#c23a63"/>
      ${night ? '<circle cx="-310" cy="-72" r="5" fill="#ffd27a"/>' : ''}`;
  }

  const PH = {
    dawn: { sky: ['#2a3566', '#b85f86', '#f6b07a'], sun: ['#ffd9a0', 1180, 428, 70], water: ['#8a77a3', '#c9807f'], bank: '#3f4470', palm: '#171f3d', glow: '#ffd9a0', wood: '#2a1a12', wall: '#b88f4d', light: '#ffe3b5', night: false },
    day:  { sky: ['#1d6b9a', '#58b2d3', '#cfe8e4'], sun: ['#fff6cc', 1260, 150, 62], water: ['#3b9bb0', '#1c6677'], bank: '#3f8f66', palm: '#14432b', glow: '#fff6cc', wood: '#3a2417', wall: '#c9a15a', light: '#9fd3e6', night: false },
    dusk: { sky: ['#34336a', '#cc5679', '#f8a95c'], sun: ['#ffc47a', 1000, 432, 80], water: ['#7d4676', '#d9795c'], bank: '#35294f', palm: '#17142b', glow: '#ffc47a', wood: '#24140e', wall: '#a67c42', light: '#ffd6a0', night: false },
    night:{ sky: ['#06161f', '#10304a', '#244961'], sun: ['#f4f1da', 1260, 140, 38], water: ['#0c2a38', '#05141b'], bank: '#08202b', palm: '#030f16', glow: '#f4f1da', wood: '#1b100b', wall: '#8a6a38', light: '#9fd3e6', night: true },
  };

  window.phaseNow = function () {
    const h = new Date(Date.now() + 5.5 * 3600e3).getUTCHours();
    return h >= 5 && h < 8 ? 'dawn' : h >= 8 && h < 16 ? 'day' : h >= 16 && h < 19 ? 'dusk' : 'night';
  };

  window.sceneSVG = function (phase) {
    const p = PH[phase] || PH.day, hy = 440;
    let stars = '';
    if (p.night) for (let i = 0; i < 46; i++) { const x = (i * 337) % 1600, y = (i * 191) % 330; stars += `<circle cx="${x}" cy="${y}" r="${i % 5 === 0 ? 2 : 1.2}" fill="#fff" opacity="${0.4 + (i % 4) * 0.15}"/>`; }
    let ripples = '';
    for (let i = 0; i < 9; i++) ripples += `<path d="M-100 ${hy + 30 + i * 34} H1800" stroke="#fff" stroke-opacity="${0.05 + (i % 3) * 0.03}" stroke-width="${2 + (i % 3)}" stroke-dasharray="${50 + i * 4} ${30 + i * 4}" ${i % 2 ? '' : 'transform="translate(40 0)"'}/>`;
    let refl = '';
    for (let i = 0; i < 8; i++) refl += `<rect x="${p.sun[1] - 70 + i * 3}" y="${hy + 8 + i * 22}" width="${140 - i * 12}" height="6" rx="3" fill="${p.glow}" opacity="${0.5 - i * 0.05}"/>`;
    const bank = `<path d="M0 ${hy} L0 ${hy - 30} Q60 ${hy - 56} 120 ${hy - 34} Q170 ${hy - 70} 230 ${hy - 38} Q330 ${hy - 62} 420 ${hy - 28} Q560 ${hy - 40} 700 ${hy - 20} Q900 ${hy - 36} 1100 ${hy - 24} Q1260 ${hy - 58} 1340 ${hy - 30} Q1450 ${hy - 64} 1520 ${hy - 36} Q1570 ${hy - 44} 1600 ${hy - 28} L1600 ${hy} Z" fill="${p.bank}"/>`;
    const near = `<path d="M0 ${hy + 90} Q120 ${hy + 40} 280 ${hy + 56} Q380 ${hy + 66} 440 ${hy + 120} L0 ${hy + 200} Z" fill="${p.palm}"/><path d="M1600 ${hy + 70} Q1500 ${hy + 24} 1390 ${hy + 44} Q1330 ${hy + 56} 1290 ${hy + 100} L1600 ${hy + 170} Z" fill="${p.palm}"/>`;
    return `<svg viewBox="0 0 1600 760" preserveAspectRatio="xMidYMid slice" role="img" aria-label="A houseboat on the backwaters">
      <defs>
        <linearGradient id="sk" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${p.sky[0]}"/><stop offset=".55" stop-color="${p.sky[1]}"/><stop offset="1" stop-color="${p.sky[2]}"/></linearGradient>
        <linearGradient id="wt" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${p.water[0]}"/><stop offset="1" stop-color="${p.water[1]}"/></linearGradient>
        <radialGradient id="gl"><stop offset="0" stop-color="${p.glow}" stop-opacity=".8"/><stop offset="1" stop-color="${p.glow}" stop-opacity="0"/></radialGradient>
        <linearGradient id="ml" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="0"/><stop offset="1" stop-color="#fff" stop-opacity=".28"/></linearGradient>
        <linearGradient id="sh" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#000" stop-opacity=".34"/><stop offset=".55" stop-color="#000" stop-opacity="0"/></linearGradient>
        <g id="bt">${boat(p.night, p.wood, '#b9822f', p.wall, p.light)}</g>
      </defs>
      <rect width="1600" height="${hy}" fill="url(#sk)"/>
      ${stars}
      <circle cx="${p.sun[1]}" cy="${p.sun[2]}" r="${p.sun[3] * 3}" fill="url(#gl)"/>
      <circle cx="${p.sun[1]}" cy="${p.sun[2]}" r="${p.sun[3]}" fill="${p.sun[0]}"/>
      ${bank}
      <rect x="0" y="${hy - 8}" width="1600" height="60" fill="url(#ml)"/>
      <rect y="${hy}" width="1600" height="320" fill="url(#wt)"/>
      ${refl}
      <g class="drift">${ripples}</g>
      <g opacity="${p.night ? 0.5 : 0.7}">
        ${palm(70, hy + 120, 330, 60, p.palm, 1.15)}${palm(190, hy + 100, 260, -40, p.palm, 0.95)}${palm(1500, hy + 110, 300, -70, p.palm, 1.1)}${palm(1390, hy + 90, 220, 40, p.palm, 0.85)}
      </g>
      ${near}
      <use href="#bt" transform="translate(1050 ${hy + 66}) scale(1 -.3)" opacity=".16"/>
      <g class="bob"><use href="#bt" transform="translate(1050 ${hy + 62}) scale(1.0)"/></g>
      <rect width="1600" height="760" fill="url(#sh)"/>
    </svg>`;
  };

  // A picture for boats that have no photo yet: a small scene, a little different for each boat
  const SK = [['#6bb9d6', '#d6ece6'], ['#f0b57c', '#f9e2c4'], ['#8fa8d8', '#dfe6f4'], ['#7fc4a4', '#e0f1e6']];
  window.boatArt = function (id) {
    const k = SK[Math.abs(Number(id) || 0) % SK.length];
    return `<svg viewBox="0 0 600 400" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
      <defs><linearGradient id="a${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${k[0]}"/><stop offset="1" stop-color="${k[1]}"/></linearGradient></defs>
      <rect width="600" height="400" fill="url(#a${id})"/>
      <path d="M0 220 Q90 190 180 214 Q300 180 420 212 Q520 190 600 214 V250 H0Z" fill="#4a9a70" opacity=".8"/>
      <rect y="236" width="600" height="164" fill="#2f8196"/>
      <path d="M0 270 H600 M0 310 H600 M0 350 H600" stroke="#fff" stroke-opacity=".12" stroke-width="3" stroke-dasharray="40 26"/>
      <g transform="translate(300 262) scale(.5)">${boat(false, '#3a2417', '#b9822f', '#c9a15a', '#bfe2ee')}</g>
    </svg>`;
  };
})();
