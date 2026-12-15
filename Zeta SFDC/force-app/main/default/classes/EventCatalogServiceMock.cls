/**
 * {@link Mock} implementation of {@link EventCatalogService}.
 */
@IsTest
public class EventCatalogServiceMock extends Mock implements EventCatalogService {
  public final Method method = new Method();

  public List<PublicEventDto> getPublishedEvents() {
    return (List<PublicEventDto>) mockedCall(
      method.getPublishedEvents(),
      new Map<String, Object>()
    );
  }

  public EventFilterOptionsDto getEventFilterOptions() {
    return (EventFilterOptionsDto) mockedCall(
      method.getEventFilterOptions(),
      new Map<String, Object>()
    );
  }

  public PublicEventDto getPublishedEvent(String campaignId) {
    return (PublicEventDto) mockedCall(
      method.getPublishedEvent(),
      new Map<String, Object>{ 'campaignId' => campaignId }
    );
  }

  public Boolean isPastEvent(String campaignId) {
    return (Boolean) mockedCall(
      method.isPastEvent(),
      new Map<String, Object>{ 'campaignId' => campaignId }
    );
  }

  public List<PublicEventDto> getMyRegistrations() {
    return (List<PublicEventDto>) mockedCall(
      method.getMyRegistrations(),
      new Map<String, Object>()
    );
  }

  public void cancelRegistration(Id campaignId) {
    mockedCall(method.cancelRegistration(), new Map<String, Object>{ 'campaignId' => campaignId });
  }

  public List<String> getCarouselImages() {
    return (List<String>) mockedCall(method.getCarouselImages(), new Map<String, Object>());
  }

  public class Method {
    public String getPublishedEvents() {
      return new ExecutionInfo().getFullName();
    }
    public String getEventFilterOptions() {
      return new ExecutionInfo().getFullName();
    }
    public String getPublishedEvent() {
      return new ExecutionInfo().getFullName();
    }
    public String isPastEvent() {
      return new ExecutionInfo().getFullName();
    }
    public String getMyRegistrations() {
      return new ExecutionInfo().getFullName();
    }
    public String cancelRegistration() {
      return new ExecutionInfo().getFullName();
    }
    public String getCarouselImages() {
      return new ExecutionInfo().getFullName();
    }
  }
}