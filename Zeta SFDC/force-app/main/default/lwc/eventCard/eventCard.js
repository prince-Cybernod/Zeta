import { LightningElement, api } from 'lwc';
import labelViewDetails from '@salesforce/label/c.Events_ViewDetails';
import labelViewDetailsFor from '@salesforce/label/c.Events_ViewDetailsFor';

const labels = {
  viewDetails: labelViewDetails,
  viewDetailsFor: labelViewDetailsFor
};

// Custom Labels only support {0}-style placeholders. The function replacement
// keeps a literal $&/$' etc. in an event name from being expanded by replace().
function formatLabel(label, values) {
  return values.reduce(
    (text, value, i) => text.replace(`{${i}}`, () => value),
    label
  );
}

/**
 * One event in the catalog grid.
 */
export default class EventCard extends LightningElement {
  labels = labels;

  @api event;

  get viewDetailsLabel() {
    return formatLabel(labels.viewDetailsFor, [this.event?.name]);
  }

  get imageStyle() {
    return `object-position: ${this.event?.imagePosition || 'center'}`;
  }

  get addressLine() {
    return [this.event?.addressStreet, this.event?.addressCity]
      .filter(Boolean)
      .join(', ');
  }

  get hasDetailUrl() {
    return !!this.event?.detailUrl;
  }

  get schoolLevelClass() {
    const level = this.event?.schoolLevel;
    return level
      ? `level-pill level-pill_${level.toLowerCase().replace(/[^a-z0-9]+/g, '-')}`
      : null;
  }

  // A cmd/ctrl/shift/alt-click or a middle-click must fall through to the
  // real href so the browser opens it in a new tab — only an unmodified
  // primary click routes through the SPA navigation instead.
  handleViewDetails(event) {
    if (
      event.defaultPrevented ||
      event.button !== 0 ||
      event.metaKey ||
      event.ctrlKey ||
      event.shiftKey ||
      event.altKey
    ) {
      return;
    }
    event.preventDefault();
    this.dispatchEvent(
      new CustomEvent('viewdetails', { detail: { eventId: this.event.id } })
    );
  }

  handleRegister(event) {
    event.stopPropagation();
    this.dispatchEvent(
      new CustomEvent('register', { detail: { eventId: this.event.id } })
    );
  }
}