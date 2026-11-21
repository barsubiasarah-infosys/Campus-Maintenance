(function () {
  "use strict";

  function readToken(styles, name) {
    return (styles.getPropertyValue(name) || "").trim();
  }

  function readJsonScript(elementId) {
    var el = document.getElementById(elementId);
    if (!el || !el.textContent) {
      return null;
    }
    try {
      return JSON.parse(el.textContent);
    } catch (_err) {
      return null;
    }
  }

  function initCharts() {
    if (typeof window.Chart !== "function") {
      return;
    }

    var styles = window.getComputedStyle(document.documentElement);
    var accent = readToken(styles, "--color-accent");
    var accentSoft = readToken(styles, "--color-accent-soft");
    var border = readToken(styles, "--color-border");
    var muted = readToken(styles, "--color-muted");
    var text = readToken(styles, "--color-text");
    var surface = readToken(styles, "--color-surface");
    var fontFamily = readToken(styles, "--font-sans");

    var commonTooltip = {
      backgroundColor: text,
      titleColor: surface,
      bodyColor: surface,
      padding: 10,
      cornerRadius: 8,
      displayColors: false,
    };

    var overTimeCanvas = document.getElementById("requests-over-time-chart");
    var overTimeData = readJsonScript("requests-over-time-data");
    if (overTimeCanvas && overTimeData && Array.isArray(overTimeData.labels)) {
      new window.Chart(overTimeCanvas, {
        type: "line",
        data: {
          labels: overTimeData.labels,
          datasets: [
            {
              label: "Requests",
              data: overTimeData.counts || [],
              borderColor: accent,
              backgroundColor: accentSoft,
              borderWidth: 2,
              pointRadius: 3,
              pointHoverRadius: 5,
              pointBackgroundColor: accent,
              pointBorderColor: surface,
              pointBorderWidth: 1.5,
              tension: 0.25,
              fill: true,
            },
          ],
        },
        options: {
          responsive: true,
          maintainAspectRatio: false,
          plugins: {
            legend: { display: false },
            tooltip: {
              backgroundColor: commonTooltip.backgroundColor,
              titleColor: commonTooltip.titleColor,
              bodyColor: commonTooltip.bodyColor,
              padding: commonTooltip.padding,
              cornerRadius: commonTooltip.cornerRadius,
              displayColors: false,
              callbacks: {
                title: function (items) {
                  if (!items.length) {
                    return "";
                  }
                  var idx = items[0].dataIndex;
                  if (Array.isArray(overTimeData.dates) && overTimeData.dates[idx]) {
                    return overTimeData.dates[idx];
                  }
                  return items[0].label || "";
                },
              },
            },
          },
          scales: {
            x: {
              grid: { display: false },
              border: { color: border },
              ticks: {
                color: muted,
                font: { family: fontFamily, size: 12 },
                maxTicksLimit: 8,
              },
            },
            y: {
              beginAtZero: true,
              grid: { color: border },
              border: { display: false },
              ticks: {
                color: muted,
                font: { family: fontFamily, size: 12 },
                precision: 0,
              },
            },
          },
        },
      });
    }

    var categoryCanvas = document.getElementById("by-category-chart");
    var categoryData = readJsonScript("by-category-data");
    if (categoryCanvas && categoryData && Array.isArray(categoryData.labels)) {
      new window.Chart(categoryCanvas, {
        type: "bar",
        data: {
          labels: categoryData.labels,
          datasets: [
            {
              label: "Requests",
              data: categoryData.counts || [],
              backgroundColor: accent,
              borderRadius: 6,
              maxBarThickness: 28,
            },
          ],
        },
        options: {
          indexAxis: "y",
          responsive: true,
          maintainAspectRatio: false,
          plugins: {
            legend: { display: false },
            tooltip: commonTooltip,
          },
          scales: {
            x: {
              beginAtZero: true,
              grid: { color: border },
              border: { display: false },
              ticks: {
                color: muted,
                font: { family: fontFamily, size: 12 },
                precision: 0,
              },
            },
            y: {
              grid: { display: false },
              border: { color: border },
              ticks: {
                color: text,
                font: { family: fontFamily, size: 12 },
              },
            },
          },
        },
      });
    }
  }

  document.addEventListener("DOMContentLoaded", initCharts);
})();
