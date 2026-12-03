package com.xch1986.lunatv_native.ui

import android.animation.AnimatorSet
import android.animation.ObjectAnimator
import android.view.View
import android.view.animation.AccelerateDecelerateInterpolator

/** TV 焦点动效：获得焦点放大 + 轻微抬升，失焦还原。统一各页面手感。 */
object FocusUtil {
    private const val SCALE = 1.06f
    private const val DURATION = 140L

    fun attach(view: View) {
        view.isFocusable = true
        view.setOnFocusChangeListener { v, hasFocus ->
            animate(v, hasFocus)
        }
    }

    fun animate(view: View, hasFocus: Boolean) {
        val scale = if (hasFocus) SCALE else 1f
        val alpha = if (hasFocus) 1f else 0.82f
        view.animate().cancel()
        val set = AnimatorSet()
        set.playTogether(
            ObjectAnimator.ofFloat(view, "scaleX", view.scaleX, scale),
            ObjectAnimator.ofFloat(view, "scaleY", view.scaleY, scale),
            ObjectAnimator.ofFloat(view, "alpha", view.alpha, alpha)
        )
        set.duration = DURATION
        set.interpolator = AccelerateDecelerateInterpolator()
        set.start()
        view.elevation = if (hasFocus) 8f else 0f
    }
}
