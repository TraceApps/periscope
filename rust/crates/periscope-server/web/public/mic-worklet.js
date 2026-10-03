// Hands the microphone's samples to the page in the order they were heard:
// the page makes them 16-bit and sends them to the computer (Screen.svelte).
class Mic extends AudioWorkletProcessor {
  process(inputs) {
    const channel = inputs[0] && inputs[0][0];
    if (channel) this.port.postMessage(channel.slice(0));
    return true;
  }
}
registerProcessor('mic', Mic);
