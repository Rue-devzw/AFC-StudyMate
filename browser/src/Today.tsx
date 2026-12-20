import {
  labels,
  discoveryOrder,
  scheduledDate,
  series,
  type Profile,
  type Schedule,
  type Series,
  type Unit,
} from "./domain";
import { Scripture } from "./PassageReader";
import type { Passage } from "./scripture";
import photo from "../../assets/images/bg_dashboard.png";

const paths: Record<string, string> = {
  list: "M8 5h13M8 12h13M8 19h13M3 5h.2M3 12h.2M3 19h.2",
  file: "M5 2h9l5 5v15H5zM14 2v6h5M9 12h6m-6 5h6",
  pen: "M4 16l12-12 4 4L8 20H4zM14 6l4 4M13 20h8",
  minus: "M5 12h14",
  plus: "M5 12h14M12 5v14",
  previous: "M15 6l-6 6 6 6",
  down: "m6 9 6 6 6-6",
  bookmark: "M6 3h12v18l-6-4-6 4Z",
  focus: "M3 9V3h6m6 0h6v6m0 6v6h-6m-6 0H3v-6",
  close: "m6 6 12 12M6 18 18 6",
  more: "M4 12h.5m7.25 0h.5m7.25 0h.5",
  Today: "M3 11 12 3l9 8v10h-6v-7H9v7H3Z",
  Study: "M4 4v16M8 4v16M12 5l4-1 5 15-4 1Z",
  Bible: "M12 6C9 4 6 4 2 5v14c4-1 7-1 10 1 3-2 6-2 10-1V5c-4-1-7-1-10 1v14",
  "My Study": "M4 4h11M4 4v16h16v-9M9 15l1-4L19 2l3 3-9 9Z",
  Churches:
    "M3 21V11l4-2m10 0 4 2v10H3m4 0V9l5-4 5 4v12M12 5V1m-2 2h4m-4 18v-6a2 2 0 1 1 4 0v6",
  Settings:
    "M3 7h4m4 0h10M3 17h10m4 0h4M7 7a2 2 0 1 0 4 0 2 2 0 1 0-4 0m6 10a2 2 0 1 0 4 0 2 2 0 1 0-4 0",
  "Catch-up": "M3 5v6h6m-6 0a9 9 0 1 1 2 7m7-11v6l4 2",
  daybreak: "M2 17h20M5 21h14M6 16a6 6 0 0 1 12 0M12 3v3M3 7l2 2m14 0 2-2",
  discovery: "M12 2a10 10 0 1 1 0 20 10 10 0 1 1 0-20Zm5 5-3 7-7 3 3-7Z",
  arrow: "M4 12h16m-6-6 6 6-6 6",
  next: "m9 6 6 6-6 6",
  display:
    "M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20ZM12 2v20m0-16 5 5m-5 0 5 5m-5 0 3 3",
  download: "M12 3v12m-5-5 5 5 5-5M4 15v6h16v-6",
  bell: "M5 11a7 7 0 0 1 14 0v4l2 3H3l2-3zm5 10h4M12 2v2",
  sync: "M21 4v6h-6m6 0a9 9 0 0 0-16-4M3 20v-6h6m-6 0a9 9 0 0 0 16 4",
  calendar: "M4 5h16v16H4ZM8 3v4m8-4v4M4 10h16",
  profile: "M12 3a4 4 0 1 1 0 8 4 4 0 1 1 0-8ZM4 21v-1a8 6 0 0 1 16 0v1",
  listen: "M3 16v-4a9 9 0 0 1 18 0v4M3 14h4v6H3zm14 0h4v6h-4Z",
  share: "M12 16V3M7 8l5-5 5 5M4 12v9h16v-9",
  search: "M10 3a7 7 0 1 0 0 14 7 7 0 1 0 0-14Zm5 12 6 6",
};
export function Icon({ name }: { name: string }) {
  return (
    <svg
      aria-hidden="true"
      width="21"
      height="21"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.7"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d={paths[name] ?? paths.Bible} />
    </svg>
  );
}
export function BookMark() {
  return (
    <svg
      width="46"
      height="46"
      viewBox="0 0 48 48"
      fill="none"
      aria-hidden="true"
    >
      <path
        d="M14 22a10 10 0 0 1 20 0M24 4v5M11 9l4 4M37 9l-4 4"
        stroke="#bd8534"
        strokeWidth="2.6"
        strokeLinecap="round"
      />
      <path
        d="M5 19q10 0 17 6v18Q15 37 5 37Zm38 0q-10 0-17 6v18q7-6 17-6Z"
        fill="currentColor"
      />
      <path
        d="M2 24v17q10-1 18 3m26-20v17q-10-1-18 3"
        stroke="currentColor"
        strokeWidth="2"
      />
    </svg>
  );
}
export function Today({
  onPassage,
  profile,
  units,
  schedule,
  completed,
  missing,
  downloaded,
  online,
  open,
  browse,
  navigate,
}: {
  onPassage: (p: Passage) => void;
  profile: Profile;
  units: Unit[];
  schedule: Schedule[];
  completed: Set<string>;
  missing: number;
  downloaded: string[];
  online: boolean;
  open: (id: string) => void;
  browse: (s?: Series) => void;
  navigate: (section: string) => void;
}) {
  const readings = [
    profile.main,
    ...series.filter((s) => s !== profile.main && profile.following[s]),
  ].map((s) => {
    const scheduled = schedule.find(
      (x) => x.series === s && x.study_date === scheduledDate(s),
    );
    const list = units
      .filter(
        (u) =>
          u.series === s && (scheduled || online || downloaded.includes(u.id)),
      )
      .flatMap((u) => u.lessons)
      .sort((a, b) =>
        s === "discovery"
          ? discoveryOrder(a.id) - discoveryOrder(b.id)
          : a.order - b.order,
      );
    const current = list.find((l) => l.id === scheduled?.lesson_id);
    return {
      s,
      current,
      unavailable:
        !!current &&
        !online &&
        !units.some(
          (u) =>
            downloaded.includes(u.id) &&
            u.lessons.some((l) => l.id === current.id),
        ),
      lesson: current ?? list.find((l) => !completed.has(l.id)) ?? list[0],
    };
  });
  const [main, ...more] = readings;
  const primary = main.lesson;
  const sunday = new Date();
  sunday.setDate(sunday.getDate() + ((7 - sunday.getDay()) % 7));
  const when = sunday.toLocaleDateString("en-GB", {
    weekday: "long",
    day: "numeric",
    month: "long",
  });
  const number = main.current?.id.match(/^(?:lesson|answer)_(\d+)$/)?.[1];
  return (
    <>
      <div className="title-row">
        <h1>Today’s study</h1>
        <button className="quiet" onClick={() => browse()}>
          Study library <Icon name="arrow" />
        </button>
      </div>
      <article
        className="spotlight"
        style={{ backgroundImage: "url(" + photo + ")" }}
      >
        <div>
          <span className="eyebrow">
            Sunday School &nbsp; / &nbsp; {labels[profile.main]}
          </span>
          <h2>{primary?.title ?? "Your study library"}</h2>
          {primary?.reading && primary.title !== primary.reading && (
            <p className="primary-ref">
              <Icon name="Bible" />
              <span>
                <Scripture text={primary.reading} onOpen={onPassage} />
              </span>
            </p>
          )}
          <p>
            {main.unavailable
              ? "Download this unit when online to study it here."
              : main.current
                ? when + (number ? " · Lesson " + number : "")
                : online
                  ? "Suggested reading from your main series"
                  : primary
                    ? "From your downloads"
                    : "Download a unit online to read it here."}
          </p>
          <button
            onClick={() =>
              primary && !main.unavailable
                ? open(primary.id)
                : browse(profile.main)
            }
          >
            {!primary || main.unavailable
              ? "Browse units"
              : completed.has(primary.id)
                ? "Revisit lesson"
                : "Read lesson"}{" "}
            <Icon name="arrow" />
          </button>
        </div>
      </article>
      <section className="weekly">
        <div className="title-row">
          <h2>Your week</h2>
          <button className="quiet" onClick={() => navigate("Settings")}>
            Manage series <Icon name="Settings" />
          </button>
        </div>
        <div className="rhythm">
          {more.map(({ s, current, lesson, unavailable }) => (
            <article key={s} className={"weekly-card " + s}>
              <div className="series-heading">
                <span className="icon">
                  <Icon
                    name={s === "discovery" || s === "daybreak" ? s : "Bible"}
                  />
                </span>
                <div>
                  <h3>{labels[s]}</h3>
                  <small>
                    {s === "daybreak"
                      ? "Daily devotion"
                      : s === "discovery"
                        ? "Wednesday evening"
                        : "Sunday School"}
                  </small>
                </div>
              </div>
              {lesson && (
                <>
                  <span className="eyebrow">
                    {current ? "Scheduled reading" : "Suggested reading"}
                  </span>
                  <button
                    className="reading-title"
                    onClick={() => (unavailable ? browse(s) : open(lesson.id))}
                  >
                    {lesson.title}
                    {unavailable && " · Download required"}
                    <Icon name="next" />
                  </button>
                </>
              )}
              <button className="quiet" onClick={() => browse(s)}>
                Browse {labels[s]} <Icon name="arrow" />
              </button>
            </article>
          ))}
          <article className="weekly-card catch">
            <div className="series-heading">
              <span className="icon">
                <Icon name="Catch-up" />
              </span>
              <div>
                <h3>Catch-up</h3>
                <small>Personal study</small>
              </div>
            </div>
            <p>
              {missing
                ? missing +
                  " past reading" +
                  (missing === 1 ? "" : "s") +
                  " to revisit."
                : schedule.length
                  ? "You’re up to date."
                  : "Missed readings appear here once the SEAR calendar is published."}
            </p>
            <button className="quiet" onClick={() => navigate("Catch-up")}>
              View catch-up <Icon name="arrow" />
            </button>
          </article>
        </div>
      </section>
      <div className="library-bar">
        <Icon name="Study" />
        <div>
          <strong>Explore all six series</strong>
          <small>
            Read ahead or revisit any lesson. Select a Scripture reference to
            open it in place.
          </small>
        </div>
        <button className="secondary" onClick={() => browse()}>
          Browse library
        </button>
      </div>
    </>
  );
}
