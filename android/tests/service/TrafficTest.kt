package com.follow.clash.service.models

import java.util.Locale
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class TrafficTest {
    private lateinit var defaultLocale: Locale

    @Before
    fun pinLocale() {
        // speedText formats through String.format, which follows the default locale.
        defaultLocale = Locale.getDefault()
        Locale.setDefault(Locale.ROOT)
    }

    @After
    fun restoreLocale() {
        Locale.setDefault(defaultLocale)
    }

    @Test
    fun `formats zero and sub-0_01KB values with minimum unit KB`() {
        assertEquals("0.00KB/s↑  0.00KB/s↓", Traffic(up = 0, down = 0).speedText)
        assertEquals("<0.01KB/s↑  0.01KB/s↓", Traffic(up = 5, down = 6).speedText)
        assertEquals("1.00KB/s↑  0.50KB/s↓", Traffic(up = 1023, down = 512).speedText)
    }

    @Test
    fun `formats speed with KB 2 decimals and MB 3 decimals without GB`() {
        assertEquals("1.00KB/s↑  2.50KB/s↓", Traffic(up = 1024, down = 2560).speedText)
        assertEquals(
            "1023.99KB/s↑  1.000MB/s↓",
            Traffic(up = 1024L * 1024 - 6, down = 1024L * 1024 - 5).speedText,
        )
        assertEquals(
            "1024.000MB/s↑  1048576.000MB/s↓",
            Traffic(up = 1024L * 1024 * 1024, down = 1024L * 1024 * 1024 * 1024).speedText,
        )
    }

    @Test
    fun `labels upload before download`() {
        val text = Traffic(up = 1, down = 2).speedText

        assertTrue(text.indexOf("↑") < text.indexOf("↓"))
        assertEquals("<0.01KB/s↑  <0.01KB/s↓", text)
    }

    @Test
    fun `formats total traffic with KB 2 decimals and MB GB 3 decimals capped at GB`() {
        assertEquals("0.00KB↑  <0.01KB↓", Traffic(up = 0, down = 3).totalText)
        assertEquals("1.50KB↑  2.50KB↓", Traffic(up = 1536, down = 2560).totalText)
        assertEquals(
            "1023.999MB↑  1.000GB↓",
            Traffic(
                up = 1024L * 1024 * 1024 - 525,
                down = 1024L * 1024 * 1024 - 524,
            ).totalText,
        )
        assertEquals(
            "1024.000GB↑  0.00KB↓",
            Traffic(up = 1024L * 1024 * 1024 * 1024, down = -1).totalText,
        )
        assertTrue(Traffic(up = Long.MAX_VALUE, down = 0).totalText.startsWith("8589934592.000GB"))
    }

    @Test
    fun `formats decimal separator consistently under comma locales`() {
        Locale.setDefault(Locale.GERMANY)
        assertEquals("1.50KB/s↑  2.500MB/s↓", Traffic(up = 1536, down = 2621440).speedText)
    }

    @Test
    fun `caches formatted output and keeps previous value on blank input`() {
        var formatCalls = 0
        val cache = TrafficTextCache { traffic ->
            formatCalls++
            traffic.totalText
        }

        assertEquals("1.00KB↑  2.00KB↓", cache.format("""{"up":1024,"down":2048}"""))
        assertEquals("1.00KB↑  2.00KB↓", cache.format("""{"up":1024,"down":2048}"""))
        assertEquals(1, formatCalls)

        assertEquals("1.00KB↑  2.00KB↓", cache.format(""))
        assertEquals(1, formatCalls)

        assertEquals("3.00KB↑  4.00KB↓", cache.format("""{"up":3072,"down":4096}"""))
        assertEquals(2, formatCalls)
    }

    @Test
    fun `derives speed from total deltas and resets cleanly`() {
        var nowNanos = 1_000_000_000L
        val tracker = TrafficSpeedTracker(nowNanos = { nowNanos })

        assertEquals(null, tracker.sample(Traffic(up = 1000, down = 2000)))

        nowNanos += 100_000_000L
        assertEquals(null, tracker.sample(Traffic(up = 2000, down = 3000)))

        nowNanos += 900_000_000L
        assertEquals(Traffic(up = 1000, down = 2000), tracker.sample(Traffic(up = 2000, down = 4000)))

        nowNanos += 2_000_000_000L
        assertEquals(Traffic(up = 500, down = 1000), tracker.sample(Traffic(up = 3000, down = 6000)))

        nowNanos += 1_000_000_000L
        assertEquals(Traffic(up = 0, down = 0), tracker.sample(Traffic(up = 100, down = 200)))

        nowNanos += 11_000_000_000L
        assertEquals(Traffic(up = 0, down = 0), tracker.sample(Traffic(up = 5000, down = 9000)))

        tracker.reset()
        nowNanos += 1_000_000_000L
        assertEquals(null, tracker.sample(Traffic(up = 9000, down = 12000)))
    }
}
