document.addEventListener("DOMContentLoaded", () => {
    const fanSelect = document.getElementById("existingFanSelect");
    const newFanSection = document.getElementById("newFanSection");
    if (fanSelect && newFanSection) {
        const toggleNewFan = () => {
            const hasExisting = fanSelect.value !== "";
            newFanSection.classList.toggle("d-none", hasExisting);
        };
        fanSelect.addEventListener("change", toggleNewFan);
        toggleNewFan();
    }

    const homeTeamSelect = document.getElementById("homeTeamSelect");
    const stadiumSelect = document.getElementById("matchStadiumSelect");
    const scheduleMatchModal = document.getElementById("scheduleMatchModal");
    if (homeTeamSelect && stadiumSelect) {
        const syncStadium = () => {
            const opt = homeTeamSelect.options[homeTeamSelect.selectedIndex];
            const stdId = opt ? opt.getAttribute("data-stadium") : null;
            if (stdId) stadiumSelect.value = stdId;
        };
        homeTeamSelect.addEventListener("change", syncStadium);
        if (scheduleMatchModal) {
            scheduleMatchModal.addEventListener("show.bs.modal", syncStadium);
        }
        syncStadium();
    }

    const goalForm = document.getElementById("addGoalForm");
    const scorerSelect = document.getElementById("goalScorerSelect");
    const goalTypeSelect = document.getElementById("goalTypeSelect");
    const goalAssistSelect = document.getElementById("goalAssistSelect");
    const goalCreditHint = document.getElementById("goalCreditHint");
    if (goalForm && scorerSelect && goalTypeSelect && goalAssistSelect) {
        const homeTeamId = goalForm.getAttribute("data-home-team") || "";
        const homeTeamName = goalForm.getAttribute("data-home-name") || "Ev Sahibi";
        const awayTeamId = goalForm.getAttribute("data-away-team") || "";
        const awayTeamName = goalForm.getAttribute("data-away-name") || "Deplasman";
        const trGoalTypes = {
            "Normal": "Normal Gol",
            "Penalty": "Penaltı",
            "Set-piece": "Duran Top",
            "Own-goal": "Kendi Kalesine"
        };

        const allAssistPlayers = Array.from(goalAssistSelect.options)
            .filter((o) => o.value !== "")
            .map((o) => ({
                value: o.value,
                text: o.textContent || "",
                team: o.getAttribute("data-team") || ""
            }));

        const syncGoalControls = () => {
            const scorerId = scorerSelect.value;
            const opt = scorerSelect.options[scorerSelect.selectedIndex];
            const scorerTeam = opt ? (opt.getAttribute("data-team") || "") : "";
            const goalType = goalTypeSelect.value;
            const goalTypeLabel = trGoalTypes[goalType] || goalType;
            const isNormal = goalType === "Normal";
            const isOwnGoal = goalType === "Own-goal";
            const prevAssist = goalAssistSelect.value;

            goalAssistSelect.innerHTML = "";
            const noneOpt = document.createElement("option");
            noneOpt.value = "";
            noneOpt.textContent = isNormal ? "Yok" : `Yok (${goalTypeLabel} — asist eklenemez)`;
            goalAssistSelect.appendChild(noneOpt);

            if (!scorerId || !isNormal) {
                goalAssistSelect.disabled = !isNormal;
                goalAssistSelect.value = "";
            } else {
                goalAssistSelect.disabled = false;
                allAssistPlayers.forEach((p) => {
                    if (p.team === scorerTeam && p.value !== scorerId) {
                        const o = document.createElement("option");
                        o.value = p.value;
                        o.textContent = p.text;
                        o.setAttribute("data-team", p.team);
                        goalAssistSelect.appendChild(o);
                    }
                });
                const stillValid = Array.from(goalAssistSelect.options).some((o) => o.value === prevAssist);
                goalAssistSelect.value = stillValid ? prevAssist : "";
            }

            if (goalCreditHint) {
                if (!scorerId) {
                    goalCreditHint.textContent = "Golü atan oyuncuyu seçin — golün yazılacağı takım ve takım arkadaşları otomatik güncellenir.";
                } else {
                    const creditedId = isOwnGoal
                        ? (scorerTeam === homeTeamId ? awayTeamId : homeTeamId)
                        : scorerTeam;
                    const creditedName = creditedId === homeTeamId ? homeTeamName : awayTeamName;
                    goalCreditHint.textContent = isNormal
                        ? `Gol ${creditedName} takımına yazılacak.`
                        : `${goalTypeLabel} ${creditedName} takımına yazılacak (asist eklenemez).`;
                }
            }
        };

        scorerSelect.addEventListener("change", syncGoalControls);
        goalTypeSelect.addEventListener("change", syncGoalControls);
        syncGoalControls();
    }

    document.querySelectorAll(".edit-team-btn").forEach((btn) => {
        btn.addEventListener("click", () => {
            document.getElementById("editTeamNo").value = btn.dataset.teamNo || "";
            document.getElementById("editTeamName").value = btn.dataset.teamName || "";
            document.getElementById("editTeamCountry").value = btn.dataset.countryNo || "";
            document.getElementById("editTeamStadium").value = btn.dataset.stadiumNo || "";
        });
    });

    document.querySelectorAll(".edit-player-btn").forEach((btn) => {
        btn.addEventListener("click", () => {
            document.getElementById("editPlayerNo").value = btn.dataset.personNo || "";
            document.getElementById("editPlayerFirst").value = btn.dataset.firstName || "";
            document.getElementById("editPlayerLast").value = btn.dataset.lastName || "";
            document.getElementById("editPlayerNat").value = btn.dataset.nationalityNo || "";
            document.getElementById("editPlayerPos").value = btn.dataset.positionNo || "";
            document.getElementById("editPlayerHeight").value = btn.dataset.heightCm || "";
        });
    });

    const adminPortalLink = document.getElementById("adminPortalLink");
    if (adminPortalLink) {
        let taskLocked = false;
        const setAdminLocked = (locked) => {
            taskLocked = locked;
            adminPortalLink.classList.toggle("opacity-50", locked);
            adminPortalLink.setAttribute("aria-disabled", locked ? "true" : "false");
            adminPortalLink.title = locked ? "Yönetim paneline geçmeden önce mevcut işleminizi tamamlayın veya iptal edin." : "";
        };

        adminPortalLink.addEventListener("click", (e) => {
            if (taskLocked) {
                e.preventDefault();
            }
        });

        document.querySelectorAll('form[data-fan-task-form="true"]').forEach((form) => {
            form.addEventListener("input", () => setAdminLocked(true));
            form.addEventListener("change", () => setAdminLocked(true));
        });

        const regModal = document.getElementById("registerFanModal");
        if (regModal) {
            regModal.addEventListener("show.bs.modal", () => setAdminLocked(true));
            regModal.addEventListener("hidden.bs.modal", () => {
                const inputs = Array.from(regModal.querySelectorAll("input[type='text'], input[type='email']"));
                const hasText = inputs.some((el) => el.value.trim() !== "");
                setAdminLocked(hasText);
            });
        }
    }

    const newClubStadiumSelect = document.getElementById("newClubStadiumSelect");
    const newClubStadiumFields = document.getElementById("newClubStadiumFields");
    if (newClubStadiumSelect && newClubStadiumFields) {
        const toggleStadiumFields = () => {
            newClubStadiumFields.classList.toggle("d-none", newClubStadiumSelect.value !== "");
        };
        newClubStadiumSelect.addEventListener("change", toggleStadiumFields);
        toggleStadiumFields();
    }

    document.querySelectorAll("input[data-filter-target]").forEach((input) => {
        const container = document.querySelector(input.getAttribute("data-filter-target"));
        const itemSelector = input.getAttribute("data-filter-item") || "tbody tr";
        const countSelector = input.getAttribute("data-filter-count");
        const countEl = countSelector ? document.querySelector(countSelector) : null;
        if (!container) return;

        const applyFilter = () => {
            const term = input.value.trim().toLowerCase();
            const items = container.querySelectorAll(itemSelector);
            let visible = 0;
            items.forEach((el) => {
                const text = (el.textContent || "").toLowerCase();
                const match = term === "" || text.includes(term);
                el.classList.toggle("d-none", !match);
                if (match) visible++;
            });
            if (countEl) {
                countEl.textContent = `${visible} kayıt`;
            }
        };

        input.addEventListener("input", applyFilter);
    });
});
