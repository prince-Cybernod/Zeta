import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import cancelRegistration from '@salesforce/apex/EventCatalogController.cancelRegistration';
import getMyRegistrations from '@salesforce/apex/EventCatalogController.getMyRegistrations';
import basePath from '@salesforce/community/basePath';
import labelAllGradesFilter from '@salesforce/label/c.Events_AllGradesFilter';
import labelBackToEvents from '@salesforce/label/c.Events_BackToEvents';
import labelCancelReservation from '@salesforce/label/c.Events_CancelReservation';
import labelCancelReservationConfirm from '@salesforce/label/c.Events_CancelReservationConfirm';
import labelCancelReservationError from '@salesforce/label/c.Events_CancelReservationError';
import labelCancelReservationKeep from '@salesforce/label/c.Events_CancelReservationKeep';
import labelCancelReservationYes from '@salesforce/label/c.Events_CancelReservationYes';
import labelLoadError from '@salesforce/label/c.Events_LoadError';
import labelEmpty from '@salesforce/label/c.Events_MyRegistrationsEmpty';
import labelLoading from '@salesforce/label/c.Events_MyRegistrationsLoading';
import labelTicketsCount from '@salesforce/label/c.Events_TicketsCount';
import labelTryAgain from '@salesforce/label/c.Events_TryAgain';

const labels = {
  backToEvents: labelBackToEvents,
  cancelReservation: labelCancelReservation,
  cancelConfirm: labelCancelReservationConfirm,
  cancelError: labelCancelReservationError,
  cancelKeep: labelCancelReservationKeep,
  cancelYes: labelCancelReservationYes,
  empty: labelEmpty,
  loading: labelLoading,
  loadError: labelLoadError,
  ticketsCount: labelTicketsCount,
  tryAgain: labelTryAgain,
  allGradesFilter: labelAllGradesFilter
};

// Custom Labels only support {0}-style placeholders. The function replacement
// keeps a literal $&/$' etc. in an event name from being expanded by replace().
function formatLabel(label, values) {
  return values.reduce(
    (text, value, i) => text.replace(`{${i}}`, () => value),
    label
  );
}

const DATE_FORMAT = new Intl.DateTimeFormat('en-US', {
  month: 'long',
  day: 'numeric',
  year: 'numeric'
});

/**
 * The logged-in parent's upcoming event registrations. Imperative, not wired
 * — EventCatalogController.getMyRegistrations is not cacheable, since its
 * result is specific to the running user.
 */
export default class EventMyRegistrations extends NavigationMixin(
  LightningElement
) {
  labels = labels;

  events = [];
  loadError = '';
  isLoading = true;

  connectedCallback() {
    this._load();
  }

  get eventsUrl() {
    return `${basePath}/events`;
  }

  get showEmptyState() {
    return !this.isLoading && !this.loadError && this.events.length === 0;
  }

  get showList() {
    return !this.isLoading && !this.loadError && this.events.length > 0;
  }

  handleRetry() {
    this._load();
  }

  async _load() {
    this.isLoading = true;
    this.loadError = '';
    try {
      const data = await getMyRegistrations();
      this.events = await Promise.all(
        data.map(async (ev) => ({
          ...this._enrichEvent(ev),
          detailUrl: await this._generateDetailUrl(ev.id)
        }))
      );
    } catch (error) {
      console.error('My event registrations failed to load', error);
      this.events = [];
      this.loadError = labels.loadError;
    } finally {
      this.isLoading = false;
    }
  }

  // Only reached for an unmodified click — eventCard lets a modified click
  // fall through to the card's own href instead of dispatching this.
  handleViewDetails(event) {
    const { eventId } = event.detail;
    this[NavigationMixin.Navigate](this._detailPageRef(eventId));
  }

  handleStartCancel(event) {
    this._updateEvent(event.currentTarget.dataset.id, {
      isConfirming: true,
      cancelError: ''
    });
  }

  handleKeep(event) {
    this._updateEvent(event.currentTarget.dataset.id, {
      isConfirming: false,
      cancelError: ''
    });
  }

  async handleConfirmCancel(event) {
    const id = event.currentTarget.dataset.id;
    this._updateEvent(id, { isCancelling: true, cancelError: '' });
    try {
      await cancelRegistration({ campaignId: id });
      this.events = this.events.filter((ev) => ev.id !== id);
    } catch (error) {
      console.error('Cancelling the reservation failed', error);
      this._updateEvent(id, {
        isCancelling: false,
        cancelError: labels.cancelError
      });
    }
  }

  _updateEvent(id, changes) {
    this.events = this.events.map((ev) => {
      if (ev.id !== id) return ev;
      return this._withLabels({ ...ev, ...changes });
    });
  }

  /**
   * Derives the per-event strings the template can't compute, so the buttons
   * and the confirm prompt each name the event they act on.
   */
  _withLabels(ev) {
    return {
      ...ev,
      confirmText: formatLabel(labels.cancelConfirm, [ev.name]),
      cancelAriaLabel: `${labels.cancelReservation}, ${ev.name}`,
      yesAriaLabel: `${labels.cancelYes}, ${ev.name}`,
      keepAriaLabel: `${labels.cancelKeep}, ${ev.name}`
    };
  }

  // The same page reference eventCatalog.js builds, so the card's link lands
  // on the same detail page.
  _detailPageRef(eventId) {
    return {
      type: 'comm__namedPage',
      attributes: { name: 'Events_Detail__c' },
      state: { id: eventId }
    };
  }

  async _generateDetailUrl(eventId) {
    try {
      return await this[NavigationMixin.GenerateUrl](
        this._detailPageRef(eventId)
      );
    } catch (error) {
      console.error('Failed to generate the event detail link', error);
      return undefined;
    }
  }

  // Matches how eventCatalog.js and eventDetail.js decorate a card — the
  // three must never drift apart.
  _enrichEvent(ev) {
    const dateLabel = this._formatDate(ev.eventDate);
    return this._withLabels({
      ...ev,
      dateLabel,
      whenLabel: ev.eventTime ? `${dateLabel} · ${ev.eventTime}` : dateLabel,
      gradeBandLabel: this._formatGradeBand(ev),
      hasImage: !!ev.imageUrl,
      ticketsLabel: formatLabel(labels.ticketsCount, [ev.ticketQuantity ?? 1]),
      isConfirming: false,
      isCancelling: false,
      cancelError: ''
    });
  }

  _formatDate(isoDate) {
    if (!isoDate) return '';
    return DATE_FORMAT.format(new Date(`${isoDate}T00:00:00`));
  }

  _formatGradeBand(ev) {
    if (ev.isAllGrades || !ev.gradeBand) return labels.allGradesFilter;
    return ev.gradeBand.split(';').filter(Boolean).join(', ');
  }
}