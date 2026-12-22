// Traduce el cursor y el teclado del escritorio a eventos dentro de la página.
globalThis.__desk = (() => {
  let pressed = null, lastClick = { time: 0, x: 0, y: 0, count: 0 }, menu = null;

  const toPage = (fx, fy) => {
    const v = window.visualViewport;
    return v ? [v.offsetLeft + fx * v.width, v.offsetTop + fy * v.height]
             : [fx * innerWidth, fy * innerHeight];
  };

  // Entra en shadow DOM y en iframes del mismo origen.
  const find = (fx, fy) => {
    let [x, y] = toPage(fx, fy), root = document, el = null;
    for (;;) {
      const next = root.elementFromPoint(x, y);
      if (!next || next === el) break;
      el = next;
      if (el.shadowRoot) { root = el.shadowRoot; continue; }
      if (el.tagName === 'IFRAME') {
        let inner = null;
        try { inner = el.contentDocument; } catch {}
        if (!inner) break;
        const r = el.getBoundingClientRect();
        x -= r.left + el.clientLeft; y -= r.top + el.clientTop;
        root = inner; continue;
      }
      break;
    }
    return { el, x, y };
  };

  const fire = (t, type, buttons, detail = 0) => {
    if (!t.el) return true;
    const init = { bubbles: true, cancelable: true, composed: true, clientX: t.x, clientY: t.y,
                   button: 0, buttons, detail };
    if (type.startsWith('pointer')) {
      return t.el.dispatchEvent(new PointerEvent(type, { ...init, pointerId: 1, pointerType: 'mouse', isPrimary: true }));
    }
    return t.el.dispatchEvent(new MouseEvent(type, init));
  };

  const active = () => {
    let el = document.activeElement;
    for (;;) {
      if (el?.shadowRoot?.activeElement) { el = el.shadowRoot.activeElement; continue; }
      if (el?.tagName === 'IFRAME') {
        try { if (el.contentDocument?.activeElement) { el = el.contentDocument.activeElement; continue; } } catch {}
      }
      return el;
    }
  };

  const noText = ['button', 'checkbox', 'radio', 'submit', 'reset', 'file', 'image', 'range', 'color', 'hidden'];
  const isField = el => !!el && !el.disabled && !el.readOnly &&
    (el.tagName === 'TEXTAREA' || (el.tagName === 'INPUT' && !noText.includes(el.type)));

  const setValue = (el, value, caret, inputType, data) => {
    const view = el.ownerDocument.defaultView;
    const proto = el.tagName === 'TEXTAREA' ? view.HTMLTextAreaElement : view.HTMLInputElement;
    Object.getOwnPropertyDescriptor(proto.prototype, 'value').set.call(el, value);
    try { el.setSelectionRange(caret, caret); } catch {}
    el.dispatchEvent(new InputEvent('input', { bubbles: true, composed: true, inputType, data }));
  };

  // Los campos email y number no informan la selección: se escribe al final.
  const range = el => {
    let start = null, end = null;
    try { start = el.selectionStart; end = el.selectionEnd; } catch {}
    return start === null ? [el.value.length, el.value.length] : [start, end];
  };

  const closeMenu = () => { menu?.remove(); menu = null; };

  // El menú nativo de <select> no puede abrirse en el monitor: se dibuja uno.
  const openMenu = select => {
    closeMenu();
    const r = select.getBoundingClientRect();
    menu = document.createElement('div');
    const below = innerHeight - r.bottom, up = below < 160 && r.top > below;
    menu.style.cssText = `position:fixed;z-index:2147483647;left:${r.left}px;min-width:${r.width}px;` +
      (up ? `bottom:${innerHeight - r.top}px;max-height:${r.top - 8}px;` : `top:${r.bottom}px;max-height:${below - 8}px;`) +
      'overflow:auto;background:#fff;color:#111;border:1px solid #999;border-radius:8px;' +
      'box-shadow:0 8px 24px #0005;font:14px -apple-system,sans-serif';
    for (const option of select.options) {
      if (option.disabled || option.hidden) continue;
      const row = document.createElement('div');
      row.textContent = option.label;
      row.style.cssText = 'padding:8px 12px;cursor:pointer' + (option.selected ? ';background:#cfe3ff' : '');
      row.addEventListener('click', event => {
        event.stopPropagation();
        select.selectedIndex = option.index;
        select.dispatchEvent(new Event('input', { bubbles: true }));
        select.dispatchEvent(new Event('change', { bubbles: true }));
        closeMenu();
      });
      menu.append(row);
    }
    document.documentElement.append(menu);
  };

  const down = (fx, fy) => {
    const t = find(fx, fy);
    pressed = t.el;
    if (menu && !menu.contains(t.el)) closeMenu();
    fire(t, 'pointerdown', 1);
    if (!fire(t, 'mousedown', 1, 1) || !t.el) return;
    const target = t.el.closest('input,textarea,select,button,a[href],[tabindex],[contenteditable]') ||
      t.el.closest('label')?.control;
    if (target) target.focus({ preventScroll: true }); else active()?.blur?.();
    if (t.el.isContentEditable) {
      const doc = t.el.ownerDocument, r = doc.caretRangeFromPoint?.(t.x, t.y);
      if (r) { const s = doc.getSelection(); s.removeAllRanges(); s.addRange(r); }
    }
  };

  const move = (fx, fy, isPressed) => {
    const t = find(fx, fy);
    for (const type of ['pointerover', 'mouseover', 'pointermove', 'mousemove']) fire(t, type, isPressed ? 1 : 0);
  };

  const up = (fx, fy) => {
    const t = find(fx, fy), start = pressed;
    pressed = null;
    fire(t, 'pointerup', 0);
    fire(t, 'mouseup', 0, 1);
    if (!t.el || !start) return;
    const target = start === t.el ? t.el : start.contains(t.el) ? start : t.el.contains(start) ? t.el : null;
    if (!target) return;
    const now = Date.now();
    const near = Math.hypot(t.x - lastClick.x, t.y - lastClick.y) < 6 && now - lastClick.time < 450;
    lastClick = { time: now, x: t.x, y: t.y, count: near ? lastClick.count + 1 : 1 };
    const at = { ...t, el: target };
    const select = target.closest('select');
    if (select && !select.disabled) openMenu(select);
    fire(at, 'click', 0, lastClick.count);
    if (lastClick.count === 2) fire(at, 'dblclick', 0, 2);
  };

  const scroll = (fx, fy, dx, dy) => {
    const t = find(fx, fy);
    if (!t.el) return;
    if (!t.el.dispatchEvent(new WheelEvent('wheel', { bubbles: true, cancelable: true, composed: true,
      clientX: t.x, clientY: t.y, deltaX: dx, deltaY: dy }))) return;
    const vertical = Math.abs(dy) >= Math.abs(dx);
    for (let el = t.el; el; el = el.parentElement || el.getRootNode().host) {
      const style = getComputedStyle(el);
      if (!/auto|scroll|overlay/.test(vertical ? style.overflowY : style.overflowX)) continue;
      const before = vertical ? el.scrollTop : el.scrollLeft;
      el.scrollBy({ left: dx, top: dy, behavior: 'instant' });
      if ((vertical ? el.scrollTop : el.scrollLeft) !== before) return;
    }
    (t.el.ownerDocument.defaultView || window).scrollBy({ left: dx, top: dy, behavior: 'instant' });
  };

  const keyEvent = (el, type, key) =>
    (el || document.body).dispatchEvent(new KeyboardEvent(type, { key, bubbles: true, cancelable: true, composed: true }));

  const insert = (el, text) => {
    if (isField(el)) {
      const [a, b] = range(el);
      setValue(el, el.value.slice(0, a) + text + el.value.slice(b), a + text.length, 'insertText', text);
    } else if (el?.isContentEditable) {
      el.ownerDocument.execCommand('insertText', false, text);
    }
  };

  const text = value => {
    const el = active(), single = [...value].length === 1;
    if (single && !keyEvent(el, 'keydown', value)) return;
    insert(el, value);
    if (single) keyEvent(el, 'keyup', value);
  };

  const focusNext = el => {
    const all = [...document.querySelectorAll('a[href],button,input,select,textarea,[tabindex],[contenteditable]')]
      .filter(e => !e.disabled && e.tabIndex >= 0 && e.getClientRects().length);
    all[(all.indexOf(el) + 1) % all.length]?.focus();
  };

  const perform = (el, key) => {
    const field = isField(el), editable = el?.isContentEditable;
    if (key === 'Escape') return closeMenu();
    if (key === 'Tab') return focusNext(el);
    if (key === 'Enter') {
      if (el?.tagName === 'TEXTAREA') return insert(el, '\n');
      if (editable) return el.ownerDocument.execCommand('insertParagraph');
      if (field) {
        el.dispatchEvent(new Event('change', { bubbles: true }));
        return el.form?.requestSubmit();
      }
      if (el && el !== document.body) el.click?.();
      return;
    }
    if (key === 'Backspace') {
      if (field) {
        let [a, b] = range(el);
        if (a === b) a -= [...el.value.slice(0, a)].pop()?.length ?? 0;
        if (a !== b) setValue(el, el.value.slice(0, a) + el.value.slice(b), a, 'deleteContentBackward', null);
      } else if (editable) el.ownerDocument.execCommand('delete');
      return;
    }
    const back = key === 'ArrowLeft' || key === 'ArrowUp', horizontal = key === 'ArrowLeft' || key === 'ArrowRight';
    if (editable) {
      el.ownerDocument.getSelection().modify('move', back ? 'backward' : 'forward', horizontal ? 'character' : 'line');
    } else if (field) {
      if (!horizontal) return;
      const [a, b] = range(el), to = back ? Math.max(0, a - 1) : Math.min(el.value.length, b + 1);
      try { el.setSelectionRange(to, to); } catch {}
    } else {
      const step = back ? -60 : 60;
      window.scrollBy({ left: horizontal ? step : 0, top: horizontal ? 0 : step, behavior: 'instant' });
    }
  };

  const key = name => {
    const el = active();
    if (keyEvent(el, 'keydown', name)) perform(el, name);
    keyEvent(el, 'keyup', name);
  };

  return { down, move, up, scroll, text, key };
})();
