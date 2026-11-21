(function () {
  "use strict";

  function initIcons() {
    if (window.lucide && typeof window.lucide.createIcons === "function") {
      window.lucide.createIcons();
    }
  }

  function initSidebar() {
    var sidebar = document.querySelector("[data-sidebar]");
    var backdrop = document.querySelector("[data-sidebar-backdrop]");
    var openBtn = document.querySelector("[data-sidebar-open]");
    var closeBtn = document.querySelector("[data-sidebar-close]");

    if (!sidebar || !openBtn) {
      return;
    }

    var isOpen = false;

    function openSidebar() {
      isOpen = true;
      sidebar.classList.remove("-translate-x-full");
      if (backdrop) {
        backdrop.classList.remove("hidden");
      }
      openBtn.setAttribute("aria-expanded", "true");
      if (closeBtn) {
        closeBtn.focus();
      }
    }

    function closeSidebar(restoreFocus) {
      if (!isOpen) {
        return;
      }
      isOpen = false;
      sidebar.classList.add("-translate-x-full");
      if (backdrop) {
        backdrop.classList.add("hidden");
      }
      openBtn.setAttribute("aria-expanded", "false");
      if (restoreFocus) {
        openBtn.focus();
      }
    }

    openBtn.addEventListener("click", function () {
      if (isOpen) {
        closeSidebar(true);
      } else {
        openSidebar();
      }
    });

    if (closeBtn) {
      closeBtn.addEventListener("click", function () {
        closeSidebar(true);
      });
    }

    if (backdrop) {
      backdrop.addEventListener("click", function () {
        closeSidebar(true);
      });
    }

    document.addEventListener("keydown", function (event) {
      if (event.key === "Escape" && isOpen) {
        closeSidebar(true);
      }
    });

    window.addEventListener("resize", function () {
      if (window.innerWidth >= 1024 && isOpen) {
        closeSidebar(false);
      }
    });
  }

  function initFlashMessages() {
    document.addEventListener("click", function (event) {
      var btn = event.target.closest("[data-flash-dismiss]");
      if (!btn) {
        return;
      }
      var item = btn.closest("[data-flash-item]");
      if (item) {
        item.remove();
      }
    });
  }

  function initModals() {
    var activeModal = null;
    var lastTrigger = null;

    function openModal(modal, trigger) {
      if (!modal) {
        return;
      }
      activeModal = modal;
      lastTrigger = trigger || document.activeElement;
      modal.classList.remove("hidden");
      modal.setAttribute("aria-hidden", "false");
      var focusTarget = modal.querySelector(
        "[data-modal-initial-focus], button, [href], input, select, textarea, [tabindex]:not([tabindex='-1'])"
      );
      if (focusTarget) {
        focusTarget.focus();
      }
    }

    function closeModal() {
      if (!activeModal) {
        return;
      }
      activeModal.classList.add("hidden");
      activeModal.setAttribute("aria-hidden", "true");
      activeModal = null;
      if (lastTrigger && typeof lastTrigger.focus === "function") {
        lastTrigger.focus();
      }
      lastTrigger = null;
    }

    document.addEventListener("click", function (event) {
      var openTrigger = event.target.closest("[data-modal-open]");
      if (openTrigger) {
        var modalId = openTrigger.getAttribute("data-modal-open");
        var modal = modalId ? document.getElementById(modalId) : null;
        openModal(modal, openTrigger);
        return;
      }

      var galleryTrigger = event.target.closest("[data-gallery-preview]");
      if (galleryTrigger) {
        var targetId = galleryTrigger.getAttribute("data-gallery-target");
        var lightbox = targetId ? document.getElementById(targetId) : null;
        if (lightbox) {
          var img = lightbox.querySelector("[data-gallery-img]");
          var caption = lightbox.querySelector("[data-gallery-caption]");
          if (img) {
            img.src = galleryTrigger.getAttribute("data-gallery-src") || "";
            img.alt = galleryTrigger.getAttribute("data-gallery-alt") || "";
          }
          if (caption) {
            caption.textContent = galleryTrigger.getAttribute("data-gallery-caption-text") || "";
          }
          openModal(lightbox, galleryTrigger);
        }
        return;
      }

      if (event.target.closest("[data-modal-close]")) {
        closeModal();
        return;
      }

      if (activeModal && event.target.hasAttribute("data-modal-backdrop")) {
        closeModal();
      }
    });

    document.addEventListener("keydown", function (event) {
      if (event.key === "Escape" && activeModal) {
        closeModal();
      }
    });
  }

  document.addEventListener("DOMContentLoaded", function () {
    initIcons();
    initSidebar();
    initFlashMessages();
    initModals();
  });
})();
