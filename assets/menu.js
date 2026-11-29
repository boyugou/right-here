/*
 * The menu on the home page that a visitor can try. No dependencies.
 *
 * Each row is a button. A row with a submenu opens and closes it (aria-expanded); one submenu at a time is open at
 * each level, as in a real menu. A row with an action fills the panel next to the menu from its data attributes,
 * which tools/render_pages.py writes from the output of `rh run <action> --dry-run --json`. The page starts with
 * Claude Code Here chosen. Native buttons keep their Tab order; arrow keys also navigate the current level.
 */
(function () {
  'use strict';

  var root = document.querySelector('.try');
  if (!root) return;
  var panel = root.querySelector('.try-panel');
  var title = panel.querySelector('.try-title');
  var command = panel.querySelector('.try-command code');
  var summary = panel.querySelector('.try-summary');
  var text = panel.querySelector('.try-text');
  var kinds = panel.querySelectorAll('.try-kind');
  var labels = panel.querySelectorAll('.try-detail-label');
  var menu = root.querySelector('.try-menu');
  var back = panel.querySelector('.try-back');
  var selected = menu.querySelector('.m-row[aria-pressed="true"]');
  var stacked = window.matchMedia('(max-width: 999px)');

  function each(list, fn) { Array.prototype.forEach.call(list, fn); }

  function ownButton(item) {
    var first = item.firstElementChild;
    return first && first.classList.contains('m-row') ? first : null;
  }

  function ownSubmenu(item) {
    var last = item.lastElementChild;
    return last && last.classList.contains('m-sub') ? last : null;
  }

  function setOpen(item, open) {
    var button = ownButton(item);
    var sub = ownSubmenu(item);
    if (!button || !sub) return;
    button.setAttribute('aria-expanded', open ? 'true' : 'false');
    item.classList.toggle('m-open', open);
    sub.hidden = !open;
    if (!open) each(sub.children, function (child) { setOpen(child, false); });
  }

  function closeOthers(item) {
    each(item.parentElement.children, function (other) {
      if (other !== item) setOpen(other, false);
    });
  }

  function showTitle() {
    title.textContent = selected.querySelector('.m-title').textContent;
  }

  function fitMenu() {
    var height = 0;
    if (!stacked.matches) {
      var top = menu.getBoundingClientRect().top;
      each(menu.querySelectorAll('.m-sub:not([hidden])'), function (sub) {
        height = Math.max(height, Math.ceil(sub.getBoundingClientRect().bottom - top));
      });
    }
    // Flyouts are taken out of the flow. Only visible ones reserve room below their parent menu.
    menu.style.minHeight = height ? height + 'px' : '';
    back.hidden = !stacked.matches;
  }

  function choose(button) {
    selected.setAttribute('aria-pressed', 'false');
    selected = button;
    button.setAttribute('aria-pressed', 'true');
    var kind = button.getAttribute('data-kind');
    var detail = button.getAttribute('data-detail');
    showTitle();
    each(kinds, function (p) { p.hidden = p.getAttribute('data-kind') !== kind; });
    command.textContent = 'rh run ' + button.getAttribute('data-action') + ' main.swift';
    summary.textContent = button.getAttribute('data-summary');
    each(labels, function (l) { l.hidden = l.getAttribute('data-detail') !== detail; });
    text.textContent = button.getAttribute('data-text');
    text.hidden = !button.getAttribute('data-text');
    if (stacked.matches) {
      panel.focus({ preventScroll: true });
      panel.scrollIntoView({ block: 'nearest' });
    }
  }

  function returnToSelection() {
    for (var sub = selected.closest('.m-sub'); sub; sub = sub.parentElement.closest('.m-sub')) {
      closeOthers(sub.parentElement);
      setOpen(sub.parentElement, true);
    }
    selected.focus();
  }

  back.addEventListener('click', returnToSelection);
  panel.addEventListener('keydown', function (event) {
    if (event.key !== 'Escape' || !stacked.matches || event.defaultPrevented) return;
    returnToSelection();
    event.preventDefault();
  });

  menu.addEventListener('click', function (event) {
    var button = event.target.closest('.m-row');
    if (!button) return;
    var item = button.parentElement;
    closeOthers(item);
    if (button.hasAttribute('aria-expanded')) {
      setOpen(item, button.getAttribute('aria-expanded') !== 'true');
    } else {
      choose(button);
    }
  });

  menu.addEventListener('keydown', function (event) {
    var button = event.target.closest('.m-row');
    if (!button || event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
    var item = button.parentElement;
    var level = item.parentElement;
    var rtl = document.documentElement.dir === 'rtl';
    var forward = rtl ? 'ArrowLeft' : 'ArrowRight';
    var backward = rtl ? 'ArrowRight' : 'ArrowLeft';
    var key = event.key;
    if (key === forward) {
      var sub = ownSubmenu(item);
      if (!sub) return;
      closeOthers(item);
      setOpen(item, true);
      sub.querySelector('.m-row').focus();
    } else if (key === backward || key === 'Escape') {
      var parent = level.parentElement.closest('.m-item');
      var branch = item.classList.contains('m-open') ? item : parent;
      if (branch) {
        setOpen(branch, false);
        ownButton(branch).focus();
      } else if (key === 'Escape' && level.querySelector('.m-open')) {
        closeOthers(item);
      } else {
        return;
      }
    } else if (['ArrowUp', 'ArrowDown', 'Home', 'End'].includes(key)) {
      var rows = Array.from(level.children).map(ownButton).filter(Boolean);
      var index = rows.indexOf(button);
      if (key === 'Home') index = 0;
      if (key === 'End') index = rows.length - 1;
      if (key === 'ArrowUp') index = (index + rows.length - 1) % rows.length;
      if (key === 'ArrowDown') index = (index + 1) % rows.length;
      closeOthers(rows[index].parentElement);
      rows[index].focus();
    } else {
      return;
    }
    event.preventDefault();
  });

  document.addEventListener('rh-languagechange', function () {
    showTitle();
    fitMenu();
  });
  var observer = new ResizeObserver(fitMenu);
  each(menu.querySelectorAll('.fmenu, .m-sub'), function (box) { observer.observe(box); });
  stacked.addEventListener('change', fitMenu);
  showTitle();
  fitMenu();
})();
