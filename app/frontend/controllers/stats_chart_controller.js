import { Controller } from "@hotwired/stimulus"
import { formatNumber } from "../lib/number_format"
import { loadECharts } from "../lib/charts/echarts"
import { mountChart } from "../lib/charts/lifecycle"
import { chartColors, chartFont, dateFormatter, timeAxisFormatter } from "../lib/charts/theme"
import { tooltipBase } from "../lib/charts/tooltip"
import { barLayout, groupStatsByTime } from "../lib/stats_time_series"

const METRES_PER_KILOMETRE = 1000.0
const METRES_PER_MILE = 1609.344
const LINE_HEIGHT = 300
// The per-sport bars are horizontal (DESIGN.md §15.1): the chart grows with
// the number of sports so a bar never gets squeezed.
const BAR_ROW = 32
const BAR_MIN_HEIGHT = 160
const BAR_CHROME = 48

// One decimal at most, in the page's locale.
const formatAxis = (value) => {
  const rounded = Math.round(Number(value) * 10) / 10
  return formatNumber(rounded, Number.isInteger(rounded) ? 0 : 1)
}

const escapeHtml = (value) => String(value).replace(/[&<>"']/g, (character) => `&#${character.charCodeAt(0)};`)

const formatDistanceNumber = (value) => new Intl.NumberFormat(document.documentElement.lang || undefined, {
  minimumFractionDigits: 1,
  maximumFractionDigits: 2,
}).format(value)

// Distance charts for the stats pages. Fetches the page's own JSON dataset
// (same endpoint, `format: :json`) and renders either stacked time bars split
// by sport (by_time) or a horizontal per-sport bar chart (by_sport,
// granularity "sport"). ECharts loads on demand; teardown aborts the fetch
// and disposes the chart for Turbo safety.
export default class extends Controller {
  static values = {
    url: String,
    inlinePayload: Object,
    granularity: String,
    sports: Object,
    unitSystem: String,
    distanceLabel: String,
    unitLabel: String,
    metreLabel: String,
    footLabel: String,
    otherSportsLabel: String,
    totalLabel: String,
    locale: { type: String, default: "en" }
  }
  static targets = ["container", "loading", "empty", "error", "legend"]

  connect() {
    this.connected = true
    this.abortController = new AbortController()
    this.mounted = null
    this.rows = null
    this.themeChanged = () => this.#rerender()
    window.addEventListener("allure:theme-changed", this.themeChanged)
    this.#showState("loading")
    this.#load()
  }

  disconnect() {
    this.connected = false
    window.removeEventListener("allure:theme-changed", this.themeChanged)
    this.abortController?.abort()
    this.mounted?.release()
    this.mounted = null
    this.abortController = null
    this.rows = null
  }

  async #load() {
    try {
      let data
      if (this.hasInlinePayloadValue) {
        data = this.inlinePayloadValue
      } else {
        const response = await fetch(this.urlValue, {
          headers: { Accept: "application/json" },
          signal: this.abortController.signal
        })
        if (!response.ok) throw new Error(`HTTP ${response.status}`)
        data = await response.json()
      }
      const rows = this.granularityValue === "sport" ? data.sports || [] : data.buckets || []
      if (!rows.length) return this.#showState("empty")
      this.rows = rows
      const rendered = await this.#render()
      if (!this.connected) return
      this.#showState(rendered === false ? "empty" : "ready")
    } catch (error) {
      if (error?.name === "AbortError") return
      if (this.connected) this.#showState("error")
    }
  }

  async #rerender() {
    if (!this.rows || !this.mounted) return
    try {
      await this.#render()
    } catch {
      if (this.connected) this.#showState("error")
    }
  }

  async #render() {
    const echarts = await loadECharts()
    if (!this.connected) return false

    const divisor = this.unitSystemValue === "imperial" ? METRES_PER_MILE : METRES_PER_KILOMETRE
    const bars = this.granularityValue === "sport"
    const model = bars ? null : groupStatsByTime(this.rows, {
      sports: this.sportsValue,
      otherLabel: this.otherSportsLabelValue,
    })
    if (!bars && (!model.periods.length || !model.series.length)) {
      this.mounted?.release()
      this.mounted = null
      this.legendTarget.replaceChildren()
      return false
    }

    const height = bars ? this.#barHeight() : LINE_HEIGHT
    const options = bars ? this.#barOptions(divisor) : this.#timeOptions(divisor, model)

    this.mounted?.release()
    this.mounted = mountChart(echarts, this.containerTarget, { height })
    this.mounted.chart.setOption(options)
    if (!bars) this.#renderLegend(model)
    return true
  }

  #barHeight() {
    return Math.max(BAR_MIN_HEIGHT, this.rows.length * BAR_ROW + BAR_CHROME)
  }

  #sportName(sportId) {
    return this.sportsValue[sportId] || `#${sportId}`
  }

  #seriesColor(series, index, colors) {
    return series.other || series.muted ? colors.secondary : colors.palette[index]
  }

  #axis(colors) {
    return {
      axisLine: { lineStyle: { color: colors.border } },
      axisTick: { show: false },
      axisLabel: { color: colors.secondary },
      splitLine: { lineStyle: { color: colors.border, type: "dashed" } }
    }
  }

  #barOptions(divisor) {
    const colors = chartColors()
    const axis = this.#axis(colors)
    const unit = this.unitLabelValue
    return {
      animation: false,
      color: colors.palette,
      textStyle: { fontFamily: chartFont() },
      grid: { left: 8, right: 8, top: 8, bottom: 8, outerBoundsMode: "same", outerBoundsContain: "all" },
      xAxis: {
        type: "value",
        name: unit,
        nameLocation: "end",
        nameTextStyle: { color: colors.secondary },
        ...axis,
        axisLabel: { ...axis.axisLabel, formatter: formatAxis }
      },
      yAxis: {
        type: "category",
        inverse: true,
        data: this.rows.map((row) => this.#sportName(row.sport_id)),
        ...axis,
        splitLine: { show: false },
        axisLabel: { ...axis.axisLabel, color: colors.text, width: 140, overflow: "truncate" }
      },
      tooltip: tooltipBase({
        trigger: "axis",
        axisPointer: { type: "shadow" },
        formatter: (params) => {
          const [point] = params
          return `<div class="hub-chart-tooltip"><div class="hub-chart-tooltip-title">${escapeHtml(point.name)}</div>` +
            `<div class="hub-chart-tooltip-detail">${formatAxis(point.value)} ${escapeHtml(unit)}</div></div>`
        }
      }),
      series: [ {
        type: "bar",
        name: this.distanceLabelValue,
        data: this.rows.map((row) => row.total_distance / divisor),
        barMaxWidth: 20,
        itemStyle: { color: colors.primary, borderRadius: [ 0, 3, 3, 0 ] }
      } ]
    }
  }

  #timeOptions(divisor, model) {
    const colors = chartColors()
    const axis = this.#axis(colors)
    const unit = this.unitLabelValue
    const axisDate = timeAxisFormatter(this.localeValue)
    const tooltipDate = dateFormatter(this.#tooltipDateOptions(), this.localeValue)
    const layout = barLayout(model.periods, {
      width: Math.max(1, this.containerTarget.clientWidth - 32),
      granularity: this.granularityValue,
    })
    const periods = new Map(model.periods.map((period) => [ period.timestamp, period ]))

    return {
      animation: false,
      color: colors.palette,
      textStyle: { fontFamily: chartFont() },
      grid: { left: 8, right: 16, top: 8, bottom: 8, outerBoundsMode: "same", outerBoundsContain: "all" },
      xAxis: {
        type: "time",
        min: layout.min,
        max: layout.max,
        ...axis,
        splitLine: { show: false },
        axisLabel: { ...axis.axisLabel, formatter: (value) => axisDate(value), hideOverlap: true }
      },
      yAxis: {
        type: "value",
        name: unit,
        nameTextStyle: { color: colors.secondary, align: "left" },
        ...axis,
        axisLine: { show: false },
        axisLabel: { ...axis.axisLabel, formatter: formatAxis }
      },
      tooltip: tooltipBase({
        trigger: "axis",
        formatter: (params) => {
          const visible = params.filter((point) => !point.data?.empty && Number(point.value[1]) > 0)
          if (!visible.length) return ""
          const first = visible[0]
          const period = periods.get(first.value[0])
          const lines = visible.map((point) => {
            const details = point.seriesName === this.otherSportsLabelValue ? point.data?.details || [] : []
            const detailLine = details.length ? `<div class="hub-chart-tooltip-detail">${details.map((detail) =>
              `${escapeHtml(detail.name)} ${escapeHtml(this.#formatDistance(detail.value))}`).join(" · ")}</div>` : ""
            return `<div>${point.marker}${escapeHtml(point.seriesName)} <span class="hub-chart-tooltip-detail">${escapeHtml(this.#formatDistance(point.value[1] * divisor))}</span></div>${detailLine}`
          })
          const several = visible.length > 1 || visible.some((point) => point.data?.sportsCount > 1)
          const total = several && period ? `<div class="hub-chart-tooltip-detail">${escapeHtml(this.totalLabelValue)} : ${escapeHtml(this.#formatDistance(period.totalDistance))}</div>` : ""
          return `<div class="hub-chart-tooltip"><div class="hub-chart-tooltip-title">${escapeHtml(tooltipDate(first.value[0]))}</div>${lines.join("")}${total}</div>`
        }
      }),
      series: model.series.map((series, index) => ({
        type: "bar",
        name: series.name,
        stack: "distance",
        data: series.data.map((point) => {
          const period = periods.get(point.timestamp)
          const color = this.#seriesColor(series, index, colors)
          const separated = !point.empty && layout.barWidth >= 8 && (period?.partsCount || 0) > 1
          return {
            value: [ point.timestamp, point.empty ? null : point.value / divisor ],
            details: point.empty ? [] : point.details,
            sportsCount: period?.sportsCount || 1,
            totalDistance: period?.totalDistance || point.value,
            empty: point.empty,
            itemStyle: point.empty
              ? { color: "transparent", borderWidth: 0, opacity: 0 }
              : { color, borderColor: colors.surface, borderWidth: separated ? 1 : 0 },
          }
        }),
        barWidth: layout.barWidth,
        barMinWidth: 4,
        barMinHeight: 3,
      })),
    }
  }

  #renderLegend(model) {
    const colors = chartColors()
    const items = model.series.map((series, index) => {
      const item = document.createElement("li")
      item.className = "stats-chart-legend-item"
      const swatch = document.createElement("span")
      swatch.className = "hub-mix-legend-swatch"
      swatch.style.backgroundColor = this.#seriesColor(series, index, colors)
      swatch.setAttribute("aria-hidden", "true")
      const name = document.createElement("span")
      name.textContent = series.name
      item.append(swatch, name)
      return item
    })
    this.legendTarget.replaceChildren(...items)
  }

  #formatDistance(metres) {
    const value = Number(metres) || 0
    if (this.unitSystemValue === "imperial") {
      const miles = value / METRES_PER_MILE
      if (miles >= 0.1) return `${formatDistanceNumber(miles)} ${this.unitLabelValue}`
      return `${formatNumber(Math.round(value / 0.3048), 0)} ${this.footLabelValue}`
    }
    if (value >= 1000) return `${formatDistanceNumber(value / 1000)} ${this.unitLabelValue}`
    return `${formatNumber(Math.round(value), 0)} ${this.metreLabelValue}`
  }

  #tooltipDateOptions() {
    switch (this.granularityValue) {
      case "year": return { year: "numeric" }
      case "month": return { month: "long", year: "numeric" }
      default: return { day: "numeric", month: "long", year: "numeric" }
    }
  }

  #showState(name) {
    for (const target of [ "loading", "empty", "error" ]) {
      this[`${target}Target`].hidden = target !== name
    }
    if (this.hasLegendTarget) this.legendTarget.hidden = name !== "ready"
  }
}
