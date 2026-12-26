(() => {
  "use strict";

  const form = document.getElementById("lead-form");
  const statusEl = document.getElementById("form-status");
  const submitBtn = document.getElementById("submit-btn");
  const yearEl = document.getElementById("year");

  if (yearEl) {
    yearEl.textContent = String(new Date().getFullYear());
  }
  if (!form || !statusEl || !submitBtn) {
    return;
  }

  const emailPattern = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
  const phonePattern = /^\+?[\d\s()-]{6,30}$/;
  const params = new URLSearchParams(window.location.search);
  let formStartedAt = Date.now();

  function limit(value, maxLength) {
    return String(value || "").trim().slice(0, maxLength);
  }

  function setStatus(message, kind) {
    statusEl.textContent = message;
    statusEl.classList.remove("is-error", "is-success");
    if (kind) {
      statusEl.classList.add(kind);
    }
  }

  function fieldValue(name) {
    const element = form.elements.namedItem(name);
    return element ? element.value : "";
  }

  function validate() {
    const name = fieldValue("name").trim();
    const contact = fieldValue("contact").trim();
    const contactMethod = fieldValue("contact_method");

    const nameInput = form.elements.namedItem("name");
    const contactInput = form.elements.namedItem("contact");

    nameInput.setAttribute("aria-invalid", name.length < 2 ? "true" : "false");
    const validContact =
      emailPattern.test(contact) ||
      (phonePattern.test(contact) && contact.replace(/\D/g, "").length >= 6);
    contactInput.setAttribute("aria-invalid", validContact ? "false" : "true");

    if (name.length < 2) {
      setStatus("Укажите имя (не менее 2 символов).", "is-error");
      nameInput.focus();
      return null;
    }
    if (!validContact) {
      setStatus("Укажите корректный номер телефона или email.", "is-error");
      contactInput.focus();
      return null;
    }
    if (!contactMethod) {
      setStatus("Выберите удобный способ связи.", "is-error");
      return null;
    }

    return {
      name: limit(name, 120),
      contact: limit(contact, 255),
      contact_method: contactMethod,
      business_info: limit(fieldValue("business_info"), 2000),
      budget: limit(fieldValue("budget"), 120),
      comment: limit(fieldValue("comment"), 3000),
      website: limit(fieldValue("website"), 100),
      metrics: {
        utm_source: limit(params.get("utm_source"), 255),
        utm_medium: limit(params.get("utm_medium"), 255),
        utm_campaign: limit(params.get("utm_campaign"), 255),
        utm_term: limit(params.get("utm_term"), 255),
        utm_content: limit(params.get("utm_content"), 255),
        referrer: limit(document.referrer, 2048),
        landing_url: limit(window.location.href, 2048),
        language: limit(navigator.language, 64),
        screen_resolution: limit(`${window.screen.width}x${window.screen.height}`, 64),
        viewport_resolution: limit(`${window.innerWidth}x${window.innerHeight}`, 64),
        user_agent: limit(navigator.userAgent, 512),
        form_fill_ms: Math.min(Math.max(Date.now() - formStartedAt, 0), 86400000),
      },
    };
  }

  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    const payload = validate();
    if (!payload) {
      return;
    }

    submitBtn.disabled = true;
    submitBtn.textContent = "Отправляем…";
    setStatus("");

    try {
      const response = await fetch("/api/leads", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      });

      if (response.ok) {
        form.reset();
        formStartedAt = Date.now();
        setStatus("Заявка принята. Мы свяжемся с вами в ближайшее время.", "is-success");
        return;
      }

      let message = "Не удалось отправить заявку. Попробуйте ещё раз позже.";
      if (response.status === 429) {
        message = "Слишком много заявок с вашего адреса. Попробуйте позже.";
      } else if (response.status === 422) {
        const data = await response.json().catch(() => null);
        if (Array.isArray(data?.detail) && data.detail.length > 0) {
          message = `Проверьте поля формы: ${data.detail[0].msg}`;
        }
      }
      setStatus(message, "is-error");
    } catch (_error) {
      setStatus("Ошибка соединения с сервером. Попробуйте ещё раз.", "is-error");
    } finally {
      submitBtn.disabled = false;
      submitBtn.textContent = "Отправить заявку";
    }
  });
})();
