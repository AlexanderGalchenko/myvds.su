(() => {
  "use strict";

  const tabs = [...document.querySelectorAll("[data-plan-type]")];
  const groups = [...document.querySelectorAll("[data-plan-group]")];

  tabs.forEach((tab) => {
    tab.addEventListener("click", () => {
      const type = tab.dataset.planType;

      tabs.forEach((item) => {
        const active = item === tab;
        item.classList.toggle("active", active);
        item.setAttribute("aria-selected", active ? "true" : "false");
      });

      groups.forEach((group) => {
        const active = group.dataset.planGroup === type;
        group.hidden = !active;
        group.setAttribute("aria-hidden", active ? "false" : "true");
      });
    });
  });
})();

(() => {
  const end = Number(document.body.dataset.winterEnd) * 1000;
  if (!end) return;
  const copy = document.querySelector(".winter-copy");
  if (copy && navigator.clipboard) {
    copy.hidden = false;
    copy.addEventListener("click", async () => {
      const code = copy.querySelector("b");
      const label = copy.querySelector("span");
      try {
        await navigator.clipboard.writeText(code.textContent);
        label.textContent = "Код скопирован";
      } catch {
        const range = document.createRange();
        range.selectNodeContents(code);
        const selection = window.getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        label.textContent = "Скопируйте вручную";
      }
    });
  }
  // Refresh open tabs at the Moscow cutoff. Avoid a reload loop on a fast client clock.
  const remaining = end - Date.now();
  if (remaining > 0) {
    const refresh = () => {
      const wait = end - Date.now();
      if (wait <= 0) location.reload();
      else setTimeout(refresh, Math.min(wait + 1000, 2147483000));
    };
    refresh();
    window.addEventListener("pageshow", event => {
      if (event.persisted && Date.now() >= end) location.reload();
    });
  }
})();
