<script lang="ts">
  import Curves from './Curves.svelte';
  import EventLog from './EventLog.svelte';
  import Legend from './Legend.svelte';
  import PersonCard from './PersonCard.svelte';
  import PlaybackControls from './PlaybackControls.svelte';
  import SpeechLog from './SpeechLog.svelte';
  import TribeCards from './TribeCards.svelte';
  import WeatherBar from './WeatherBar.svelte';
</script>

<aside class="sidebar">
  <WeatherBar />
  <PlaybackControls />
  <TribeCards />
  <SpeechLog />
  <PersonCard />
  <Curves />
  <EventLog />
  <Legend />
</aside>
