/**
 * {@link QueueableEnqueuer} that hands the job to {@link System#enqueueJob}.
 */
public with sharing class SystemQueueableEnqueuer implements QueueableEnqueuer {
  public void enqueue(Queueable job) {
    System.enqueueJob(job);
  }

  public void attachFinalizer(Finalizer finalizer) {
    if (System.isQueueable()) {
      System.attachFinalizer(finalizer);
    }
  }
}