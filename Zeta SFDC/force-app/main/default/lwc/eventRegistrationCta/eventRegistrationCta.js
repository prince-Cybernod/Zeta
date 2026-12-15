import { LightningElement, api } from 'lwc';
import labelRegister from '@salesforce/label/c.Events_Register';
import labelRegistered from '@salesforce/label/c.Events_Registered';
import labelRegisterFor from '@salesforce/label/c.Events_RegisterFor';
import labelRegistrationClosed from '@salesforce/label/c.Events_RegistrationClosed';
import labelSoldOut from '@salesforce/label/c.Events_SoldOut';

const labels = {
  register: labelRegister,
  registerFor: labelRegisterFor,
  registered: labelRegistered,
  soldOut: labelSoldOut,
  registrationClosed: labelRegistrationClosed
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
 * The registration control for one event, in whichever of its five states
 * applies. Shared by the card grid and the detail view so the two can never
 * disagree about when an event can still be registered for.
 */
export default class EventRegistrationCta extends LightningElement {
  labels = labels;

  @api event;

  get hasRegistrationUrl() {
    return !!this.event?.registrationUrl;
  }

  get registerLabel() {
    return formatLabel(labels.registerFor, [this.event?.name]);
  }

  handleRegister() {
    // The anchor navigates on its own; this only tells an ancestor it happened.
    this.dispatchEvent(
      new CustomEvent('register', { detail: { eventId: this.event.id } })
    );
  }
}