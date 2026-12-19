import { useRef, type ReactNode } from "react";
import { labels, series, type Profile } from "./domain";
import { Icon } from "./Today";

const sections = {
  series: { icon: "Study", title: "Study series", group: "Study" },
  reader: { icon: "Bible", title: "Lesson reader", group: "Study" },
  reminders: { icon: "bell", title: "Reminders", group: "Study" },
  downloads: { icon: "download", title: "Offline downloads", group: "Study" },
  appearance: { icon: "display", title: "Appearance", group: "Display" },
  profiles: { icon: "profile", title: "Profiles & PIN", group: "Personal" },
  account: { icon: "sync", title: "Account & sync", group: "Personal" },
} as const;

export type Section = keyof typeof sections;
const keys = Object.keys(sections) as Section[];

export function Settings({
  profile,
  selected,
  select,
  panels,
  downloadCount,
}: {
  profile: Profile;
  selected?: Section;
  select: (key?: Section) => void;
  panels: Record<Section, ReactNode>;
  downloadCount: number;
}) {
  const active = selected ?? "series";
  const detail = useRef<HTMLHeadingElement>(null);
  const list = useRef<HTMLHeadingElement>(null);
  const summaries: Record<Section, string> = {
    series:
      labels[profile.main] +
      " · " +
      series.filter((s) => profile.following[s]).length +
      " followed",
    reader:
      (profile.translation === "kjv" ? "KJV" : "Shona") + ", guides and audio",
    reminders:
      series.filter((s) => profile.following[s] && profile.reminders[s])
        .length + " active",
    downloads: downloadCount
      ? downloadCount + " saved on this device"
      : "Units and Bibles",
    appearance:
      profile.colour[0].toUpperCase() +
      profile.colour.slice(1) +
      " · " +
      Math.round(profile.textSize * 100) +
      "% text",
    profiles: profile.name,
    account: "Sign in and sync your study",
  };
  function open(key?: Section) {
    select(key);
    requestAnimationFrame(() => {
      (key ? detail : list).current?.focus({ preventScroll: true });
      window.scrollTo(0, 0);
    });
  }
  return (
    <div className="settings" data-open={!!selected}>
      <h1 ref={list} tabIndex={-1}>
        Settings
      </h1>
      <div className="settings-layout">
        <div
          className="settings-menu"
          role="group"
          aria-label="Settings categories"
        >
          {["Study", "Display", "Personal"].map((group) => (
            <section key={group}>
              <h2 className="eyebrow">{group}</h2>
              {keys
                .filter((key) => sections[key].group === group)
                .map((key) => (
                  <button
                    key={key}
                    aria-label={sections[key].title}
                    aria-current={active === key ? "true" : undefined}
                    onClick={() => open(key)}
                  >
                    <Icon name={sections[key].icon} />
                    <span>
                      {sections[key].title}
                      <small>{summaries[key]}</small>
                    </span>
                    <Icon name="next" />
                  </button>
                ))}
            </section>
          ))}
        </div>
        <section
          className="settings-detail card"
          aria-labelledby="section-title"
        >
          <button className="quiet settings-back" onClick={() => open()}>
            <Icon name="next" />
            All settings
          </button>
          <h2 id="section-title" ref={detail} tabIndex={-1}>
            {sections[active].title}
          </h2>
          <div key={active}>{panels[active]}</div>
        </section>
      </div>
    </div>
  );
}
