import { cronJobs } from 'convex/server';

import { internal } from './_generated/api';

const crons = cronJobs();

// 03:47 UTC: quiet hours, and away from the other apps' 03:30 backups.
crons.daily('retention sweep', { hourUTC: 3, minuteUTC: 47 }, internal.maintenance.sweep, {});

export default crons;
