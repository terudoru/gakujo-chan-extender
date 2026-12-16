import React, { useRef, useState } from "react";
import { TextInput } from "@astryxdesign/core/TextInput";
import {
  ArrowLeft,
  ChevronRight,
  Copy,
  List,
  Plus,
  Share2,
} from "lucide-react";
import { shareDetails, validName } from "./study.mjs";
import { CandidateOverlaps } from "./components/CandidateOverlaps.jsx";
import { ActionLink, Button, Modal } from "./ui.jsx";

export function Lists({
  state,
  byCode,
  candidateIndex,
  year,
  activeId,
  setId,
  mutate,
  openCourse,
  search,
  base,
}) {
  const [editing, setEditing] = useState(null),
    [name, setName] = useState(""),
    [deleteTarget, setDeleteTarget] = useState(null),
    [shared, setShared] = useState(null),
    [saving, setSaving] = useState(false);
  const linkInput = useRef(null);

  const list = state.lists.find((l) => l.id === activeId) ?? state.lists[0];
  async function saveName(event) {
    event.preventDefault();
    if (saving || !name.trim()) return;
    const id = editing.id ?? crypto.randomUUID();
    setSaving(true);
    try {
      const saved = await mutate((s) => {
        const n = validName(name);
        if (editing.id === null) {
          s.lists.push({ id, name: n, codes: [] });
          return;
        }
        const target = s.lists.find((l) => l.id === id);
        if (!target) throw Error("リストが見つかりません。");
        if (target.name !== editing.name)
          throw Error("別の画面で名前が変わりました。リストを開き直してください。");
        target.name = n;
      });
      if (saved) {
        setId(id);
        setEditing(null);
      }
    } finally {
      setSaving(false);
    }
  }
  function sharing() {
    setShared({
      ...shareDetails(list, year, base),
      copied: false,
      failed: false,
    });
  }
  return (
    <section className="page-content">
      <div className="split list-heading">
        <span>{state.lists.length}件のリスト</span>
        <Button
          label="リストを作成"
          variant="secondary"
          icon={<Plus size={15} />}
          onClick={() => {
            setName("");
            setEditing({ id: null });
          }}
        />
      </div>
      <div className="lists-layout">
        <nav aria-label="候補リスト一覧">
          {state.lists.map((l) => (
            <button
              className={"list-nav" + (l.id === list.id ? " chosen" : "")}
              key={l.id}
              onClick={() => setId(l.id)}
            >
              <List size={16} />
              <strong>{l.name}</strong>
              <small>{l.codes.length}</small>
              <ChevronRight size={14} />
            </button>
          ))}
        </nav>
        <div className="list-details">
          <div className="split">
            <h2>{list.name}</h2>
            <Button
              label="共有"
              icon={<Share2 size={15} />}
              size="sm"
              variant="secondary"
              onClick={sharing}
            />
          </div>
          <div className="list-controls">
            <ActionLink
              onClick={() => {
                setName(list.name);
                setEditing({ id: list.id, name: list.name });
              }}
            >
              名前を変更
            </ActionLink>
            {state.lists.length > 1 && (
              <ActionLink onClick={() => setDeleteTarget(list)}>
                リストを削除
              </ActionLink>
            )}
          </div>
          {!list.codes.length ? (
            <div className="empty">
              <p>このリストにはまだ授業がありません。</p>
              <Button label="授業を探す" variant="secondary" onClick={search} />
            </div>
          ) : (
            <ul className="result-list">
              {list.codes.map((code) => (
                <li key={code}>
                  <div>
                    {byCode.has(code) ? (
                      <button
                        className="title-link"
                        onClick={() => openCourse(byCode.get(code))}
                      >
                        {byCode.get(code).title}
                      </button>
                    ) : (
                      <strong>要確認　{code}</strong>
                    )}
                    <small>{[code, byCode.get(code)?.period, byCode.get(code)?.schedule].filter(Boolean).join(" · ")}</small>
                    <CandidateOverlaps course={byCode.get(code)} index={candidateIndex} onOpenCourse={openCourse} />
                  </div>
                  <ActionLink
                    onClick={() =>
                      mutate((s) => {
                        const target = s.lists.find((l) => l.id === list.id);
                        if (target)
                          target.codes = target.codes.filter((k) => k !== code);
                      })
                    }
                  >
                    候補から外す
                  </ActionLink>
                </li>
              ))}
            </ul>
          )}
        </div>
      </div>
      {editing && (
        <Modal
          title={editing.id !== null ? "リスト名を変更" : "候補リストを作成"}
          close={() => { if (!saving) setEditing(null); }}
        >
          <form className="form-stack" onSubmit={saveName}>
            <TextInput
              label="リスト名"
              value={name}
              onChange={setName}
              maxLength={80}
              isDisabled={saving}
            />
            <Button
              variant="primary"
              label="保存"
              type="submit"
              isLoading={saving}
              isDisabled={saving || !name.trim()}
            />
          </form>
        </Modal>
      )}
      {deleteTarget && (
        <Modal title="リストを削除" close={() => setDeleteTarget(null)}>
          <p>
            「{deleteTarget.name}
            」を削除します。時間割に選んだ授業は引き続き表示されます。
          </p>
          <Button
            label="削除する"
            variant="primary"
            onClick={async () => {
              if (
                await mutate((s) => {
                  const target = s.lists.find((l) => l.id === deleteTarget.id);
                  if (!target) return;
                  if (
                    target.name !== deleteTarget.name ||
                    target.codes.length !== deleteTarget.codes.length ||
                    target.codes.some((code, i) => code !== deleteTarget.codes[i])
                  )
                    throw Error("リストが更新されました。内容を確認してください。");
                  if (s.lists.length < 2)
                    throw Error("候補リストは1件以上必要です。");
                  s.lists = s.lists.filter((l) => l.id !== deleteTarget.id);
                })
              )
                setDeleteTarget(null);
            }}
          />
        </Modal>
      )}
      {shared && (
        <Modal title="候補リストを共有" close={() => setShared(null)}>
          <p>
            受け取った人は「{shared.name}」の{shared.count}
            件を、自分用にコピーして編集できます。リンクには作成時のリスト名と科目コードが入ります。
          </p>
          <label className="input-label">
            共有リンク
            <input ref={linkInput} readOnly value={shared.link} onFocus={(e) => e.target.select()} />
          </label>
          {shared.failed && (
            <p role="status">リンクをコピーできませんでした。選択したリンクを手動でコピーしてください。</p>
          )}
          <Button
            variant="primary"
            label={shared.copied ? "コピーしました" : "リンクをコピー"}
            icon={<Copy size={15} />}
            onClick={async () => {
              const field = linkInput.current;
              let copied = false;
              try {
                await navigator.clipboard.writeText(shared.link);
                copied = true;
              } catch {
                if (field && field === linkInput.current) {
                  field.focus();
                  field.select();
                }
              }
              setShared((current) => current === shared
                ? { ...shared, copied, failed: !copied }
                : current);
            }}
          />
        </Modal>
      )}
    </section>
  );
}
export function SharedList({ list, byCode, copy, copying, dismiss }) {
  return (
    <section className="shared page-content">
      <span className="meta-line">
        <Share2 size={15} />
        共有された候補リスト
      </span>
      <h1>{list.name}</h1>
      <p>
        {list.codes.length}件の授業を自分のリストに保存して、時間割を組めます。
      </p>
      <div className="actions">
        <Button
          label="自分用にコピー"
          variant="primary"
          icon={<Copy size={16} />}
          onClick={copy}
          isLoading={copying}
          isDisabled={copying}
        />
        <ActionLink onClick={dismiss}>
          <ArrowLeft size={14} />
          自分の時間割へ
        </ActionLink>
      </div>
      <ul className="result-list">
        {list.codes.map((code) => (
          <li key={code}>
            <div>
              <strong>{byCode.get(code)?.title ?? "開講情報を要確認"}</strong>
              <small>
                {code}　{byCode.get(code)?.period}　{byCode.get(code)?.schedule}
              </small>
            </div>
          </li>
        ))}
      </ul>
    </section>
  );
}
