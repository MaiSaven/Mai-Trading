/**
 * MaiOrderFlowAccelPrimitive — LWC v5 Series Primitive
 *
 * Draws MaiOrderFlow Bull/Bear Accel callout badges directly on the chart canvas:
 *   ↘ BEAR ACCEL
 *   Δ -6.3K · R 1.83× · Δr 2.55×
 */

function formatDeltaCompact(val) {
  const sign = val >= 0 ? '+' : '-';
  const abs = Math.abs(val);
  if (abs >= 1000) return `${sign}${(abs / 1000).toFixed(1)}K`;
  return `${sign}${Math.round(abs)}`;
}

class MaiOrderFlowAccelRenderer {
  constructor(source) {
    this._source = source;
  }

  draw(target) {
    const { _chart: chart, _series: series, _signals: signals } = this._source;
    if (!chart || !series || !signals || signals.length === 0) return;

    const timeScale = chart.timeScale();

    const drawBadges = (ctx, hpr = 1, vpr = 1) => {
      const pr = (hpr + vpr) / 2;

      signals.forEach((sig) => {
        const rawX = timeScale.timeToCoordinate(sig.time);
        const rawY = series.priceToCoordinate(sig.price);
        if (rawX === null || rawX === undefined || rawY === null || rawY === undefined) return;

        const isBear = sig.type === 'BEAR_ACCEL';
        const x = Math.round(rawX * hpr);
        const anchorY = Math.round(rawY * vpr);

        const titleText = isBear ? '↘ BEAR ACCEL' : '↗ BULL ACCEL';
        const subText = `Δ ${formatDeltaCompact(sig.delta)} · R ${Number(sig.r_ratio).toFixed(2)}× · Δr ${Number(sig.delta_ratio).toFixed(2)}×`;

        ctx.save();

        const fontTitle = `700 ${Math.round(10 * pr)}px Inter, system-ui, sans-serif`;
        const fontSub = `600 ${Math.round(9 * pr)}px monospace`;

        ctx.font = fontTitle;
        const w1 = ctx.measureText(titleText).width;
        ctx.font = fontSub;
        const w2 = ctx.measureText(subText).width;

        const padX = 8 * pr;
        const padY = 5 * pr;
        const lineGap = 3 * pr;
        const boxW = Math.max(w1, w2) + padX * 2;
        const boxH = 10 * pr + 9 * pr + lineGap + padY * 2;
        const pointerH = 6 * pr;
        const offset = 8 * pr;
        const radius = 6 * pr;

        const boxX = Math.round(x - boxW / 2);
        const boxY = isBear
          ? Math.round(anchorY - offset - pointerH - boxH)
          : Math.round(anchorY + offset + pointerH);

        // Colors
        const bg = isBear ? 'rgba(30, 15, 22, 0.92)' : 'rgba(10, 30, 24, 0.92)';
        const border = isBear ? 'rgba(244, 63, 94, 0.75)' : 'rgba(16, 185, 129, 0.75)';
        const titleColor = isBear ? '#FDA4AF' : '#6EE7B7';
        const subColor = '#E2E8F0';

        // Rounded box path
        ctx.beginPath();
        ctx.roundRect(boxX, boxY, boxW, boxH, radius);
        ctx.fillStyle = bg;
        ctx.fill();
        ctx.lineWidth = Math.max(1, 1.2 * pr);
        ctx.strokeStyle = border;
        ctx.stroke();

        // Pointer triangle toward candle high/low
        ctx.beginPath();
        if (isBear) {
          const tipY = boxY + boxH + pointerH;
          ctx.moveTo(x - 4 * pr, boxY + boxH);
          ctx.lineTo(x + 4 * pr, boxY + boxH);
          ctx.lineTo(x, tipY);
        } else {
          const tipY = boxY - pointerH;
          ctx.moveTo(x - 4 * pr, boxY);
          ctx.lineTo(x + 4 * pr, boxY);
          ctx.lineTo(x, tipY);
        }
        ctx.closePath();
        ctx.fillStyle = border;
        ctx.fill();

        // Text
        ctx.textAlign = 'left';
        ctx.textBaseline = 'top';

        ctx.font = fontTitle;
        ctx.fillStyle = titleColor;
        ctx.fillText(titleText, boxX + padX, boxY + padY);

        ctx.font = fontSub;
        ctx.fillStyle = subColor;
        ctx.fillText(subText, boxX + padX, boxY + padY + 10 * pr + lineGap);

        ctx.restore();
      });
    };

    if (typeof target.useBitmapCoordinateSpace === 'function') {
      target.useBitmapCoordinateSpace(({ context, horizontalPixelRatio, verticalPixelRatio }) => {
        drawBadges(context, horizontalPixelRatio, verticalPixelRatio);
      });
    } else if (typeof target.useMediaCoordinateSpace === 'function') {
      target.useMediaCoordinateSpace(({ context }) => {
        drawBadges(context, 1, 1);
      });
    }
  }
}

class MaiOrderFlowAccelPaneView {
  constructor(source) {
    this._renderer = new MaiOrderFlowAccelRenderer(source);
  }
  zOrder() {
    return 'normal';
  }
  renderer() {
    return this._renderer;
  }
}

class MaiOrderFlowAccelPrimitive {
  constructor() {
    this._signals = [];
    this._chart = null;
    this._series = null;
    this._requestUpdate = null;
    this._paneViews = [new MaiOrderFlowAccelPaneView(this)];
  }

  attached({ chart, series, requestUpdate }) {
    this._chart = chart;
    this._series = series;
    this._requestUpdate = requestUpdate;
    if (this._requestUpdate) this._requestUpdate();
  }

  detached() {
    this._chart = null;
    this._series = null;
    this._requestUpdate = null;
  }

  updateAllViews() {}

  paneViews() {
    return this._paneViews;
  }

  setSignals(signals) {
    this._signals = signals || [];
    if (this._requestUpdate) this._requestUpdate();
  }
}

export { MaiOrderFlowAccelPrimitive };
