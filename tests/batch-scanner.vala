int main (string[] args)
{
    string mode = args.length > 1 ? args[1] : "timing";
    var loop = new MainLoop ();
    var scanner = Scanner.get_instance ();
    int starts = 0, waits = 0, pages = 0;
    int64 deadline = 0, cancel_at = 0;
    bool passed = false;
    scanner.page_done.connect (() => { pages++; });
    scanner.batch_phase.connect ((waiting, end, duration) => {
        if (waiting)
        {
            waits++;
            if (mode == "live")
            {
                if (waits == 1)
                {
                    assert (duration == 6000);
                    scanner.update_page_delay (10000);
                }
                else if (waits == 2)
                {
                    assert (duration == 10000 && end == deadline + 4000000);
                    Timeout.add (300, () => {
                        scanner.update_page_delay (5000);
                        return Source.REMOVE;
                    });
                }
                else if (waits == 3)
                    assert (duration == 5000 && end == deadline - 5000000);
                else
                {
                    assert (waits == 4 && starts == 2 && pages == 2 && duration == 5000);
                    scanner.cancel ();
                }
            }
            deadline = end;
            assert (pages > 0);
            assert (end > get_monotonic_time ());
            if (mode == "cancel")
            {
                cancel_at = get_monotonic_time ();
                scanner.cancel ();
            }
            if (mode == "quit")
            {
                int64 before = get_monotonic_time ();
                scanner.free ();
                assert (get_monotonic_time () - before < 500000);
                passed = true;
                loop.quit ();
            }
        }
        else
        {
            starts++;
            if (starts == 2)
            {
                if (mode == "live")
                {
                    assert (waits == 3 && get_monotonic_time () >= deadline);
                    assert (get_monotonic_time () - deadline < 500000);
                    return;
                }
                if (mode == "timing")
                {
                    int64 delta = get_monotonic_time () - deadline;
                    assert (delta >= 0 && delta < 500000);
                    assert (waits == 1);
                    stdout.printf ("deadline difference: %" + int64.FORMAT + " us\n", delta);
                }
                if (mode == "zero") assert (waits == 0);
                scanner.cancel ();
            }
        }
    });
    scanner.scan_failed.connect ((code, message) => {
        assert (code == Sane.Status.CANCELLED);
        if (mode == "cancel")
        {
            assert (starts == 1 && waits == 1);
            assert (get_monotonic_time () - cancel_at < 500000);
            stdout.printf ("cancel latency: %" + int64.FORMAT + " us\n", get_monotonic_time () - cancel_at);
        }
        passed = true;
        loop.quit ();
    });
    scanner.document_done.connect (() => {
        assert (mode == "single" && pages == 1 && starts == 0 && waits == 0);
        passed = true;
        loop.quit ();
    });
    Timeout.add_seconds (12, () => { stderr.printf ("TIMEOUT\n"); loop.quit (); return Source.REMOVE; });
    var options = new ScanOptions ();
    options.dpi = 25;
    options.scan_mode = ScanMode.COLOR;
    options.depth = 8;
    options.type = mode == "single" ? ScanType.SINGLE : ScanType.BATCH;
    options.side = ScanSide.FRONT;
    options.paper_width = 500;
    options.paper_height = 500;
    options.page_delay = mode == "zero" ? 0 : (mode == "timing" ? 800 : 6000);
    bool submitted = false;
    scanner.update_devices.connect (() => {
        if (!submitted) { submitted = true; scanner.scan ("test:0", options); }
    });
    scanner.start ();
    loop.run ();
    if (mode != "quit") scanner.free ();
    assert (passed);
    stdout.printf ("PASS %s (starts=%d, waits=%d, pages=%d)\n", mode, starts, waits, pages);
    return 0;
}
