/**
 * MaiOrderFlowZonesPrimitive — LWC v5 Series Primitive
 *
 * Draws Supply / Demand zones with Buyers % / Sellers % progress bars and EST. Δ / REAL Δ:
 *   Buyers  41% [====      ]
 *   Sellers 59% [======    ]
 *          EST. Δ -18%
 */

class MaiOrderFlowZonesRenderer {
  constructor(source) {
    this._source = source;
  }

  draw(target) {
    const { _chart: chart, _series: series, _zones: zones } = this._source;
    if (!chart || !series || !zones || zones.length === 0) return;

    const timeScale = chart.timeScale();

    const drawZones = (ctx, hpr = 1, vpr = 1, width = 1000) => {
      const pr = (hpr + vpr) / 2;

      zones.forEach((z) => {
        const rawX1 = timeScale.timeToCoordinate(z.start_time);
        const rawYTop = series.priceToCoordinate(z.top);
        const rawYBot = series.priceToCoordinate(z.bot);

        if (rawYTop === null || rawYTop === undefined || rawYBot === null || rawYBot === undefined) return;

        // If start_time is scrolled off left, clamp x1 to left edge
        const x1 = rawX1 !== null && rawX1 !== undefined ? Math.round(rawX1 * hpr) : 0;

        let rawX2 = timeScale.timeToCoordinate(z.end_time);
        let x2;
        if (!z.mitigated) {
          // Extend active zones cleanly past latest candle
          x2 = rawX2 !== null && rawX2 !== undefined
            ? Math.min(width, Math.round((rawX2 + 120) * hpr))
            : width;
        } else {
          x2 = rawX2 !== null && rawX2 !== undefined ? Math.round(rawX2 * hpr) : width;
        }

        if (x2 <= x1 || x2 < 0) return;

        const yTop = Math.round(Math.min(rawYTop, rawYBot) * vpr);
        const yBot = Math.round(Math.max(rawYTop, rawYBot) * vpr);
        const boxH = Math.max(4 * pr, yBot - yTop);
        const boxW = Math.max(10 * pr, x2 - x1);

        const isSupply = z.kind === 'SUPPLY';
        const fillCol = isSupply
          ? (z.mitigated ? 'rgba(239, 68, 68, 0.05)' : 'rgba(239, 68, 68, 0.13)')
          : (z.mitigated ? 'rgba(16, 185, 129, 0.05)' : 'rgba(16, 185, 129, 0.13)');
        const borderCol = isSupply
          ? (z.mitigated ? 'rgba(239, 68, 68, 0.25)' : 'rgba(244, 63, 94, 0.65)')
          : (z.mitigated ? 'rgba(16, 185, 129, 0.25)' : 'rgba(16, 185, 129, 0.65)');

        ctx.save();

        // Zone shaded rectangle
        ctx.fillStyle = fillCol;
        ctx.fillRect(x1, yTop, boxW, boxH);
        ctx.lineWidth = Math.max(1, 1.2 * pr);
        ctx.strokeStyle = borderCol;
        ctx.strokeRect(x1, yTop, boxW, boxH);

        // Draw Buyers % / Sellers % progress bars if zone is wide enough
        if (boxW >= 90 * pr && !z.mitigated) {
          const buyersPct = z.buyers_pct ?? 50;
          const sellersPct = z.sellers_pct ?? 50;
          const estDelta = z.est_delta_pct ?? (buyersPct - sellersPct);

          const fontSize = Math.round(9.5 * pr);
          const barW = Math.round(68 * pr);
          const barH = Math.round(5.5 * pr);
          const labelW = Math.round(64 * pr);
          const panelW = labelW + barW + 16 * pr;
          const panelH = Math.round(34 * pr);

          // Position panel centered vertically on the zone, near left-middle of visible zone
          const panelX = Math.max(8 * pr, x1 + 10 * pr);
          const midY = yTop + boxH / 2;
          const panelY = Math.round(midY - panelH / 2);

          // Subtle backing pill for readability over candles
          ctx.fillStyle = 'rgba(15, 23, 42, 0.82)';
          ctx.beginPath();
          ctx.roundRect(panelX - 4 * pr, panelY - 2 * pr, panelW, panelH + 4 * pr, 5 * pr);
          ctx.fill();

          ctx.font = `700 ${fontSize}px Inter, system-ui, sans-serif`;
          ctx.textBaseline = 'middle';

          // Row 1: Buyers %
          const row1Y = panelY + 7 * pr;
          ctx.textAlign = 'right';
          ctx.fillStyle = '#10B981';
          ctx.fillText(`Buyers ${buyersPct}%`, panelX + labelW, row1Y);

          const barX = panelX + labelW + 6 * pr;
          // Track
          ctx.fillStyle = 'rgba(255, 255, 255, 0.12)';
          ctx.beginPath();
          ctx.roundRect(barX, row1Y - barH / 2, barW, barH, barH / 2);
          ctx.fill();
          // Fill
          if (buyersPct > 0) {
            ctx.fillStyle = '#0D9488';
            ctx.beginPath();
            ctx.roundRect(barX, row1Y - barH / 2, Math.max(barH, barW * (buyersPct / 100)), barH, barH / 2);
            ctx.fill();
          }

          // Row 2: Sellers %
          const row2Y = panelY + 19 * pr;
          ctx.textAlign = 'right';
          ctx.fillStyle = '#F43F5E';
          ctx.fillText(`Sellers ${sellersPct}%`, panelX + labelW, row2Y);

          // Track
          ctx.fillStyle = 'rgba(255, 255, 255, 0.12)';
          ctx.beginPath();
          ctx.roundRect(barX, row2Y - barH / 2, barW, barH, barH / 2);
          ctx.fill();
          // Fill
          if (sellersPct > 0) {
            ctx.fillStyle = '#E11D48';
            ctx.beginPath();
            ctx.roundRect(barX, row2Y - barH / 2, Math.max(barH, barW * (sellersPct / 100)), barH, barH / 2);
            ctx.fill();
          }

          // Row 3: EST. Δ or REAL Δ
          const row3Y = panelY + 30 * pr;
          ctx.font = `800 ${Math.round(8.5 * pr)}px Inter, system-ui, sans-serif`;
          ctx.textAlign = 'center';
          ctx.fillStyle = estDelta > 0 ? '#34D399' : estDelta < 0 ? '#FB7185' : '#94A3B8';
          const prefix = z.data_source === 'REAL' ? 'REAL Δ' : 'EST. Δ';
          const deltaLabel = `${prefix} ${estDelta >= 0 ? '+' : ''}${estDelta}%`;
          ctx.fillText(deltaLabel, barX + barW / 2, row3Y);
        }

        ctx.restore();
      });
    };

    if (typeof target.useBitmapCoordinateSpace === 'function') {
      target.useBitmapCoordinateSpace(({ context, horizontalPixelRatio, verticalPixelRatio, bitmapSize }) => {
        drawZones(context, horizontalPixelRatio, verticalPixelRatio, bitmapSize.width);
      });
    } else if (typeof target.useMediaCoordinateSpace === 'function') {
      target.useMediaCoordinateSpace(({ context, mediaSize }) => {
        drawZones(context, 1, 1, mediaSize.width);
      });
    }
  }
}

class MaiOrderFlowZonesPaneView {
  constructor(source) {
    this._renderer = new MaiOrderFlowZonesRenderer(source);
  }
  zOrder() {
    return 'bottom';
  }
  renderer() {
    return this._renderer;
  }
}

class MaiOrderFlowZonesPrimitive {
  constructor() {
    this._zones = [];
    this._chart = null;
    this._series = null;
    this._requestUpdate = null;
    this._paneViews = [new MaiOrderFlowZonesPaneView(this)];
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

  setZones(zones) {
    this._zones = zones || [];
    if (this._requestUpdate) this._requestUpdate();
  }
}

export { MaiOrderFlowZonesPrimitive };
