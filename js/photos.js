// Free photos (CC0, from the WordPress.org Photo Directory). If one fails to load, the drawn art shows instead.
(function () {
  const B = 'https://pd.w.org/';
  window.PHOTOS = {
    houseboat: { src: B + '2024/01/2965a02de08ee272.99309840-768x1367.jpg', by: 'Balu B', alt: 'A houseboat at Pallathuruthy, Alappuzha' },
    kathakali: { src: B + '2024/02/45765c1099b65bd92.69280539-768x1152.jpg', by: 'Shahana', alt: 'A Kathakali performer in full costume' },
    snakeboat: { src: B + '2024/02/26565c30b8666d138.72148101-768x1663.jpg', by: 'Balu B', alt: 'The tip of a chundan vallam snake boat on still water' },
    tea: { src: B + '2024/02/51765c1e62117b510.40111413-768x1024.jpg', by: 'Hardeep Asrani', alt: 'Tea plantations of Munnar' },
    food: { src: B + '2026/06/5096a2bf133387d59.67644097-768x1024.jpeg', by: 'Bigul Malayi', alt: 'Fried fish served on a banana leaf' }
  };
  window.photo = function (key, cls) {
    const p = window.PHOTOS[key];
    return `<img src="${p.src}" alt="${p.alt}" loading="${key === 'houseboat' ? 'eager' : 'lazy'}" decoding="async" referrerpolicy="no-referrer" ${cls ? `class="${cls}"` : ''} onerror="window.photoFail(this)">`;
  };
  window.photoFail = function (img) {
    const box = img.parentElement;
    if (box && box.dataset.scene) box.insertAdjacentHTML('afterbegin', window.sceneSVG(window.phaseNow()).replace('<svg', '<svg aria-hidden="true" preserveAspectRatio="xMaxYMid slice"'));
    const cap = box && box.querySelector('.cap'); if (cap) cap.remove();
    img.remove();
  };
})();
