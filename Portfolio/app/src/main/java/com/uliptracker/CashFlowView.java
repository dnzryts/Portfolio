package com.uliptracker;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.MotionEvent;
import android.view.View;

/** Month columns: money in rises above the line (green), money out drops below it (red), with a dot for the net. */
public class CashFlowView extends View {
    public interface OnPick { void picked(int month); }

    private double[] in = new double[0], out = new double[0];
    private String[] labels = new String[0];
    private int selected = 0;
    private OnPick onPick;
    private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float dp;
    private float grow = 1;

    public CashFlowView(Context c) {
        super(c);
        dp = c.getResources().getDisplayMetrics().density;
    }

    public void set(double[] in, double[] out, String[] labels, int selected, boolean animate) {
        this.in = in; this.out = out; this.labels = labels; this.selected = selected;
        if (animate) {
            android.animation.ValueAnimator va = android.animation.ValueAnimator.ofFloat(0, 1);
            va.setDuration(650);
            va.setInterpolator(new android.view.animation.DecelerateInterpolator(2f));
            va.addUpdateListener(new android.animation.ValueAnimator.AnimatorUpdateListener() {
                @Override public void onAnimationUpdate(android.animation.ValueAnimator a) { grow = (float) a.getAnimatedValue(); invalidate(); }
            });
            va.start();
        } else { grow = 1; invalidate(); }
    }

    public void setOnPick(OnPick l) { onPick = l; }

    public void select(int i) { selected = i; invalidate(); }

    @Override public boolean onTouchEvent(MotionEvent e) {
        if (in.length == 0) return false;
        if (e.getAction() == MotionEvent.ACTION_DOWN) { getParent().requestDisallowInterceptTouchEvent(true); return true; }
        if (e.getAction() == MotionEvent.ACTION_UP) {
            int i = (int) (e.getX() / (getWidth() / (float) in.length));
            i = Math.max(0, Math.min(in.length - 1, i));
            selected = i;
            invalidate();
            if (onPick != null) onPick.picked(i);
            return true;
        }
        return true;
    }

    @Override protected void onDraw(Canvas c) {
        int n = in.length;
        if (n == 0) return;
        float w = getWidth(), h = getHeight();
        float labelH = 18 * dp;
        float top = 6 * dp, bottom = h - labelH;
        double max = 1;
        for (int i = 0; i < n; i++) max = Math.max(max, Math.max(in[i], out[i]));
        // split the height in proportion to the biggest in and out, so one side doesn't waste space
        double maxIn = 1, maxOut = 1;
        for (int i = 0; i < n; i++) { maxIn = Math.max(maxIn, in[i]); maxOut = Math.max(maxOut, out[i]); }
        float zero = top + (float) ((bottom - top) * maxIn / (maxIn + maxOut));
        float scale = (float) ((bottom - top) / (maxIn + maxOut));
        float col = w / n, bw = Math.min(col * 0.56f, 26 * dp), r = Math.min(bw / 2, 6 * dp);

        p.setStyle(Paint.Style.FILL);
        for (int i = 0; i < n; i++) {
            float cx = col * i + col / 2;
            boolean sel = i == selected;
            if (sel) {
                p.setColor((Ui.ACCENT & 0x00FFFFFF) | 0x1C000000);
                c.drawRoundRect(new RectF(col * i + 2 * dp, top - 4 * dp, col * (i + 1) - 2 * dp, bottom + 2 * dp), 10 * dp, 10 * dp, p);
            }
            float hi = (float) (in[i] * scale * grow), ho = (float) (out[i] * scale * grow);
            p.setColor(sel ? Ui.GREEN : (Ui.GREEN & 0x00FFFFFF) | 0xB0000000);
            if (hi > 0.5f) c.drawRoundRect(new RectF(cx - bw / 2, zero - hi, cx + bw / 2, zero), r, r, p);
            p.setColor(sel ? Ui.RED : (Ui.RED & 0x00FFFFFF) | 0xB0000000);
            if (ho > 0.5f) c.drawRoundRect(new RectF(cx - bw / 2, zero, cx + bw / 2, zero + ho), r, r, p);
            // net dot
            float net = (float) ((in[i] - out[i]) * scale * grow);
            p.setColor(Ui.TEXT);
            c.drawCircle(cx, zero - net, 3.2f * dp, p);
            // month label
            p.setColor(sel ? Ui.TEXT : Ui.SUB);
            p.setTextSize(10.5f * dp);
            p.setTextAlign(Paint.Align.CENTER);
            p.setFakeBoldText(sel);
            c.drawText(labels[i], cx, h - 4 * dp, p);
        }
        p.setColor(Ui.OUTLINE);
        p.setStrokeWidth(dp);
        c.drawLine(0, zero, w, zero, p);
    }
}
