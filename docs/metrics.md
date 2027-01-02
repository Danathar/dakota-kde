# Pull request metrics

## Measure

Acceptance rate is the share of closed pull requests that were merged:

```
merged / (merged + closed without merging)
```

Open pull requests are not counted. Count over a stated period, for example
the last 30 days, and count automated update pull requests (Dependabot,
Renovate, Update Dakota, Update KDE, Update Plasma) separately from the rest.

## Where to see the numbers

No script or workflow here computes or stores this rate. Read the counts from
the repository's **Pull requests** tab with these search filters:

| Count | Filter |
| --- | --- |
| Merged | `is:pr is:merged` |
| Closed without merging | `is:pr is:closed is:unmerged` |

To limit a period, add `closed:>=YYYY-MM-DD`.
