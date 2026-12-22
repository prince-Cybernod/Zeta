import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { NavigationMixin } from 'lightning/navigation';
import getEmails from '@salesforce/apex/StudentTimelineController.getEmails';

// The server's no-access message speaks of notes and tasks, so the list says its own.
const LOAD_ERROR = 'Unable to load the emails. Check your access to this record, then refresh.';

// "Sent to parent@…" or "Received from Pat Smith"; nothing when the address is blank.
const detail = ({ Incoming, ToAddress, FromName, FromAddress }) => {
  const who = Incoming ? FromName || FromAddress : ToAddress;
  return who && `${Incoming ? 'Received from' : 'Sent to'} ${who}`;
};

export default class ApplicationEmails extends NavigationMixin(LightningElement) {
  @api recordId;
  emails = [];
  error;
  loading = true;
  wiredEmails;

  @wire(getEmails, { recordId: '$recordId' })
  loadEmails(result) {
    this.wiredEmails = result;
    const { data, error } = result;
    this.loading = !(data || error);
    this.error = error ? LOAD_ERROR : undefined;
    this.emails = (data ?? []).map((email) => ({
      ...email,
      subject: email.Subject || '(No subject)',
      detail: detail(email),
      tag: email.Incoming ? 'Received' : 'Sent',
      tagClass: `slds-badge tag ${email.Incoming ? 'received' : 'sent'}`
    }));
  }

  get title() {
    return this.emails.length ? `Emails (${this.emails.length})` : 'Emails';
  }

  get isEmpty() {
    return !this.loading && !this.emails.length;
  }

  refresh() {
    this.loading = true;
    // A failed refresh shows through the wire's error.
    return refreshApex(this.wiredEmails)
      .catch(() => {})
      .finally(() => {
        this.loading = false;
      });
  }

  openEmail(event) {
    event.preventDefault();
    this[NavigationMixin.Navigate]({
      type: 'standard__recordPage',
      attributes: { recordId: event.currentTarget.dataset.id, actionName: 'view' }
    });
  }
}
