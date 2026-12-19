// Which notification an order is due, from its real state. Nothing the caller
// says matters: the same order always gives the same answer.

const store = (event) => ({ event, to: 'store', askedBy: 'customer' });
const customer = (event) => ({ event, to: 'customer', askedBy: 'owner' });

/** {event, to, askedBy} for an order (from readOrder), or null when no notification is due. */
export function eventFor(order) {
  const pay = order.payment?.state;
  switch (order.status) {
    case 'sent':
      if (pay === 'due' && order.updatedAtMs === order.createdAtMs) return store('placed');
      if (pay === 'checking') return store('receipt');
      if (pay === 'rejected') return customer('rejected');
      return null;
    case 'cancelled': return store('cancelled');
    case 'confirmed': return customer('confirmed');
    case 'ready': return customer('ready');
    case 'declined': return customer('declined');
    default: return null;
  }
}
