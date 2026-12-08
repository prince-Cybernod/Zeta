/**
 * Enqueues a {@link Queueable}, so a job that chains another can be tested without running it.
 */
public interface QueueableEnqueuer {
  void enqueue(Queueable job);

  /**
   * Attaches a finalizer to the running queueable, so a chain survives the job failing uncaught.
   */
  void attachFinalizer(Finalizer finalizer);
}