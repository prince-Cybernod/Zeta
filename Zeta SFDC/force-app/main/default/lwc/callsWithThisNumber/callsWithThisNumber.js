import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import getCalls from '@salesforce/apex/CallsWithThisNumberController.getCalls';
import saveCallNote from '@salesforce/apex/CallsWithThisNumberController.saveNote';
import LOCALE from '@salesforce/i18n/locale';
import TIME_ZONE from '@salesforce/i18n/timeZone';

// The server sends each call's tone: in, missed, out or unreached.
const ICONS = {
  in: 'utility:incoming_call',
  missed: 'utility:missed_call',
  out: 'utility:outbound_call',
  unreached: 'utility:outbound_call'
};

const LOAD_ERROR = 'Unable to load calls. Refresh the page to try again.';
const SAVE_ERROR = 'Unable to save the note. Try again.';

// Days in the user's own time zone: a yyyy-mm-dd key, and labels like a text thread.
const DAY_PARTS = new Intl.DateTimeFormat('en-US', { timeZone: TIME_ZONE, year: 'numeric', month: '2-digit', day: '2-digit' });
const DAY = new Intl.DateTimeFormat(LOCALE, { timeZone: TIME_ZONE, weekday: 'short', month: 'short', day: 'numeric' });
const DAY_IN_OTHER_YEAR = new Intl.DateTimeFormat(LOCALE, { timeZone: TIME_ZONE, weekday: 'short', month: 'short', day: 'numeric', year: 'numeric' });

// Built from the date parts, so it doesn't depend on how a browser lays out a date.
function dayKey(date) {
  const { year, month, day } = Object.fromEntries(DAY_PARTS.formatToParts(date).map(({ type, value }) => [type, value]));
  return `${year}-${month}-${day}`;
}

function dayLabel(key, date) {
  const today = dayKey(new Date());
  if (key === today) {
    return 'Today';
  }
  // The calendar day before today (not "24 hours ago", which misses on the night the clocks change).
  const [year, month, day] = today.split('-').map(Number);
  if (key === new Date(Date.UTC(year, month - 1, day - 1)).toISOString().slice(0, 10)) {
    return 'Yesterday';
  }
  return (key.startsWith(today.slice(0, 4)) ? DAY : DAY_IN_OTHER_YEAR).format(date);
}

export default class CallsWithThisNumber extends LightningElement {
  @api recordId;
  calls = [];
  error;
  loaded = false;
  // The call whose note is open for editing.
  editingId;
  noteError;
  saving = false;
  wiredCalls;

  @wire(getCalls, { recordId: '$recordId' })
  loadCalls(result) {
    this.wiredCalls = result;
    const { data, error } = result;
    this.loaded = Boolean(data || error);
    this.error = error ? error.body?.message || LOAD_ERROR : undefined;
    this.calls = (data ?? []).map((call) => {
      // Zoom saves +1XXXXXXXXXX: shown as (212) 555-0101, and a click dials it in Zoom Phone, not the
      // computer's default (FaceTime on a Mac).
      const digits = /^\+?1?(\d{3})(\d{3})(\d{4})$/.exec(call.familyNumber ?? '');
      const date = new Date(call.startedAt);
      const day = dayKey(date);
      return {
        ...call,
        rowClass: `call call_${call.tone}`,
        icon: ICONS[call.tone],
        heading: [call.direction, call.result, call.duration].filter(Boolean).join(' · '),
        number: digits ? `(${digits[1]}) ${digits[2]}-${digits[3]}` : call.familyNumber,
        dialLink: digits && `zoomphonecall://+1${digits.slice(1).join('')}`,
        // Who called → who was called.
        fromTo: (call.direction === 'Inbound' ? [call.familyName, call.staff] : [call.staff, call.familyName]).filter(Boolean).join(' → '),
        noteText: call.notes || 'Add a note…',
        noteClass: call.notes ? 'notes note-edit' : 'notes note-edit note-empty',
        day,
        dayLabel: dayLabel(day, date)
      };
    });
  }

  // Newest first, as the server sends them, with a label above each day.
  get days() {
    const days = [];
    for (const call of this.calls) {
      if (days.at(-1)?.key !== call.day) {
        days.push({ key: call.day, label: call.dayLabel, calls: [] });
      }
      days.at(-1).calls.push({ ...call, editing: call.id === this.editingId });
    }
    return days;
  }

  get title() {
    return `Calls with this number (${this.calls.length})`;
  }

  get hasCalls() {
    return this.calls.length > 0;
  }

  async editNote(event) {
    // A note being saved stays open until it is done.
    if (this.saving) {
      return;
    }
    this.editingId = event.currentTarget.dataset.id;
    this.noteError = undefined;
    // Once it opens: ready to type, with Save and Cancel in view.
    await Promise.resolve();
    this.template.querySelector('lightning-textarea.note-input').focus();
    this.template.querySelector('.note-actions').scrollIntoView({ block: 'nearest' });
  }

  cancelNote() {
    this.editingId = undefined;
  }

  // Saved on the call activity, then the box reloads to show it.
  async saveNote() {
    const { taskId } = this.calls.find(({ id }) => id === this.editingId);
    this.saving = true;
    try {
      await saveCallNote({ taskId, note: this.template.querySelector('lightning-textarea.note-input').value });
      await refreshApex(this.wiredCalls);
      this.editingId = undefined;
    } catch (error) {
      this.noteError = error.body?.message || SAVE_ERROR;
    } finally {
      this.saving = false;
    }
  }
}