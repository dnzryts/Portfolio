package com.uliptracker;

import android.app.job.JobParameters;
import android.app.job.JobService;

/** Periodic background job: refresh prices, then post alerts for big moves. */
public class AlertJob extends JobService {
    private Thread worker;

    @Override
    public boolean onStartJob(final JobParameters params) {
        worker = new Thread(new Runnable() {
            @Override public void run() {
                boolean retry = AlertWork.run(AlertJob.this);
                jobFinished(params, retry);
            }
        });
        worker.start();
        return true;
    }

    @Override
    public boolean onStopJob(JobParameters params) {
        if (worker != null) worker.interrupt();
        return true;
    }
}
