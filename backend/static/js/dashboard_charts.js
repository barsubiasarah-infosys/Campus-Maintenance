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

  function initHorizontalBarChart(canvasId, scriptId, theme) {
    var canvas = document.getElementById(canvasId);
    var data = readJsonScript(scriptId);
    if (!canvas || !data || !Array.isArray(data.labels)) {
      return;
    }

    new window.Chart(canvas, {
      type: "bar",
      data: {
        labels: data.labels,
        datasets: [
          {
            label: "Requests",
            data: data.counts || [],
            backgroundColor: theme.accent,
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
          tooltip: theme.tooltip,
        },
        scales: {
          x: {
            beginAtZero: true,
            grid: { color: theme.border },
            border: { display: false },
            ticks: {
              color: theme.muted,
              font: { family: theme.fontFamily, size: 12 },
              precision: 0,
            },
          },
          y: {
            grid: { display: false },
            border: { color: theme.border },
            ticks: {
              color: theme.text,
              font: { family: theme.fontFamily, size: 12 },
            },
          },
        },
      },
    });
  }

  function initCharts() {
    if (typeof window.Chart !== "function") {
      return;
    }

    var styles = window.getComputedStyle(document.documentElement);
    var theme = {
      accent: readToken(styles, "--color-accent"),
      accentSoft: readToken(styles, "--color-accent-soft"),
      border: readToken(styles, "--color-border"),
      muted: readToken(styles, "--color-muted"),
      text: readToken(styles, "--color-text"),
      surface: readToken(styles, "--color-surface"),
      fontFamily: readToken(styles, "--font-sans"),
    };
    theme.tooltip = {
      backgroundColor: theme.text,
      titleColor: theme.surface,
      bodyColor: theme.surface,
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
              borderColor: theme.accent,
              backgroundColor: theme.accentSoft,
              borderWidth: 2,
              pointRadius: 3,
              pointHoverRadius: 5,
              pointBackgroundColor: theme.accent,
              pointBorderColor: theme.surface,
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
              backgroundColor: theme.tooltip.backgroundColor,
              titleColor: theme.tooltip.titleColor,
              bodyColor: theme.tooltip.bodyColor,
              padding: theme.tooltip.padding,
              cornerRadius: theme.tooltip.cornerRadius,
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
              border: { color: theme.border },
              ticks: {
                color: theme.muted,
                font: { family: theme.fontFamily, size: 12 },
                maxTicksLimit: 8,
              },
            },
            y: {
              beginAtZero: true,
              grid: { color: theme.border },
              border: { display: false },
              ticks: {
                color: theme.muted,
                font: { family: theme.fontFamily, size: 12 },
                precision: 0,
              },
            },
          },
        },
      });
    }

    initHorizontalBarChart("by-category-chart", "by-category-data", theme);
    initHorizontalBarChart("by-building-chart", "by-building-data", theme);
  }

  document.addEventListener("DOMContentLoaded", initCharts);
})();
