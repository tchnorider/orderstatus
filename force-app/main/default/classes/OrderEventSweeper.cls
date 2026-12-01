public class OrderEventSweeper implements Schedulable {
    public void execute(SchedulableContext context) {
        System.enqueueJob(new OrderEventDrainer(null));
    }
}
