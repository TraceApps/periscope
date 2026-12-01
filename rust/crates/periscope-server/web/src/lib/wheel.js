// A wheel as whole notches, as the agent viewer's and the app's: a touchpad
// or a smooth wheel sends many small movements, which add up to one notch
// at a time (50 px, 3 lines or 1 page) rather than a notch each.

const PER = [50, 3, 1];

/** Returns a function taking a wheel event's deltaX, deltaY and deltaMode,
 *  and giving the whole notches now due ({ x, y }, signed), keeping the
 *  rest for the next event. */
export function wheelNotches() {
  let sx = 0, sy = 0;
  return (deltaX, deltaY, deltaMode = 0) => {
    const per = PER[deltaMode] ?? 50;
    sx += deltaX || 0;
    sy += deltaY || 0;
    const x = Math.trunc(sx / per), y = Math.trunc(sy / per);
    sx -= x * per;
    sy -= y * per;
    return { x, y };
  };
}
