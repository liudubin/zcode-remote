import UIKit

final class BubbleCell: UITableViewCell {
    static let id = "bubble"
    let label = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        label.numberOfLines = 0
        label.font = UIFont.systemFont(ofSize: 15)
        label.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            label.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),
            label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
        ])
    }

    required init?(coder: NSCoder) { fatalError("no coder") }

    func configure(_ msg: Msg) {
        switch msg.role {
        case "user":
            label.textColor = UIColor(white: 0.06, alpha: 1)
            label.backgroundColor = Theme.accent
        case "bot":
            label.textColor = Theme.text
            label.backgroundColor = Theme.card
        default:
            label.textColor = Theme.dim
            label.backgroundColor = Theme.sysBubble
        }
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        label.attributedText = NSAttributedString(
            string: msg.text,
            attributes: [
                .font: UIFont.monospacedSystemFont(ofSize: 14, weight: .regular),
                .paragraphStyle: style,
                .foregroundColor: Theme.text,
            ])
        label.layer.cornerRadius = 12
        label.layer.masksToBounds = true
    }
}

final class ChatVC: UIViewController, UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate {
    private var msgs: [Msg] = []
    private let table = UITableView(frame: .zero, style: .plain)
    private let composer = UIView()
    private let input = UITextField()
    private let sendBtn = UIButton(type: .system)
    private let statusLabel = UILabel()
    private var composerBottom: NSLayoutConstraint!
    private var busy = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        title = "ZCode Local"

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "gearshape"), style: .plain,
            target: self, action: #selector(openSettings))
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "plus.message"), style: .plain,
            target: self, action: #selector(newSession))

        statusLabel.font = UIFont.systemFont(ofSize: 11)
        statusLabel.textColor = Theme.dim
        statusLabel.textAlignment = .center
        statusLabel.text = "启动中…"

        table.translatesAutoresizingMaskIntoConstraints = false
        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.keyboardDismissMode = .interactive
        table.register(BubbleCell.self, forCellReuseIdentifier: BubbleCell.id)
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 64
        view.addSubview(table)

        composer.translatesAutoresizingMaskIntoConstraints = false
        composer.backgroundColor = Theme.bg
        view.addSubview(composer)

        input.translatesAutoresizingMaskIntoConstraints = false
        input.backgroundColor = Theme.input
        input.textColor = Theme.text
        input.attributedPlaceholder = NSAttributedString(
            string: "给 ZCode 派活…", attributes: [.foregroundColor: Theme.dim])
        input.font = UIFont.systemFont(ofSize: 15)
        input.layer.cornerRadius = 16
        let left = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 1))
        input.leftView = left
        input.leftViewMode = .always
        input.delegate = self
        input.returnKeyType = .send
        input.enablesReturnKeyAutomatically = true
        composer.addSubview(input)

        sendBtn.translatesAutoresizingMaskIntoConstraints = false
        sendBtn.setTitle("发送", for: .normal)
        sendBtn.titleLabel?.font = UIFont.boldSystemFont(ofSize: 15)
        sendBtn.setTitleColor(Theme.accent, for: .normal)
        sendBtn.addTarget(self, action: #selector(doSend), for: .touchUpInside)
        composer.addSubview(sendBtn)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        composer.addSubview(statusLabel)

        composerBottom = composer.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            table.bottomAnchor.constraint(equalTo: composer.topAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            composer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            composer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            composerBottom,

            input.topAnchor.constraint(equalTo: composer.topAnchor, constant: 8),
            input.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -6),
            input.leadingAnchor.constraint(equalTo: composer.leadingAnchor, constant: 12),
            input.trailingAnchor.constraint(equalTo: sendBtn.leadingAnchor, constant: -10),
            input.heightAnchor.constraint(equalToConstant: 40),

            sendBtn.centerYAnchor.constraint(equalTo: input.centerYAnchor),
            sendBtn.trailingAnchor.constraint(equalTo: composer.trailingAnchor, constant: -12),
            sendBtn.widthAnchor.constraint(equalToConstant: 52),

            statusLabel.topAnchor.constraint(equalTo: input.bottomAnchor, constant: 6),
            statusLabel.bottomAnchor.constraint(equalTo: composer.safeAreaLayoutGuide.bottomAnchor, constant: -4),
            statusLabel.leadingAnchor.constraint(equalTo: composer.leadingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: composer.trailingAnchor, constant: -12),
            statusLabel.heightAnchor.constraint(equalToConstant: 16),
        ])

        NotificationCenter.default.addObserver(
            self, selector: #selector(kbWillShow(_:)), name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(kbWillHide(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)

        msgs = [Msg(role: "sys", text: "启动中…")]
        table.reloadData()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let v = Engine.shared.bootstrap(progress: { m in
                DispatchQueue.main.async { self.setStatus(m) }
            })
            DispatchQueue.main.async {
                if v.hasPrefix("v") {
                    self.msgs = [Msg(role: "sys", text: "node \(v) 就绪\n\n" + (Engine.shared.hasKey
                        ? "开始派活。工作目录: Documents/zhome/projects"
                        : "先点右上角 ⚙ 填 API key（z.ai 或 bigmodel 开放平台）"))]
                } else {
                    self.msgs = [Msg(role: "sys", text: "启动失败：\n\(v)")]
                }
                self.refreshStatus()
                self.table.reloadData()
            }
        }
    }

    private func setStatus(_ s: String) { statusLabel.text = s }

    private func refreshStatus() {
        var s = "glm-4.7"
        if let sid = Engine.shared.sessionId { s += " · \(sid.prefix(20))…" }
        if !Engine.shared.hasKey { s += " · 未配置 key" }
        statusLabel.text = s
    }

    // MARK: actions

    @objc private func doSend() {
        guard !busy else { return }
        let text = (input.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if !Engine.shared.hasKey {
            let a = UIAlertController(title: "未配置 API key", message: "点右上角 ⚙ 先填 key", preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "去设置", style: .default) { _ in self.openSettings() })
            a.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(a, animated: true)
            return
        }
        input.text = nil
        input.resignFirstResponder()
        msgs.append(Msg(role: "user", text: text))
        let placeholder = msgs.count
        msgs.append(Msg(role: "bot", text: "思考中…"))
        busy = true
        table.reloadData()
        scrollToBottom()
        setStatus("运行中…（长任务最长 15 分钟）")
        Engine.shared.send(text) { [weak self] reply in
            guard let self = self else { return }
            if placeholder < self.msgs.count {
                self.msgs[placeholder] = Msg(role: "bot", text: reply)
            } else {
                self.msgs.append(Msg(role: "bot", text: reply))
            }
            self.busy = false
            self.table.reloadData()
            self.scrollToBottom()
            self.refreshStatus()
        }
    }

    @objc private func newSession() {
        Engine.shared.sessionId = nil
        msgs.append(Msg(role: "sys", text: "已开新会话"))
        table.reloadData()
        scrollToBottom()
        refreshStatus()
    }

    @objc private func openSettings() {
        let vc = SettingsVC()
        present(UINavigationController(rootViewController: vc), animated: true)
    }

    @objc private func kbWillShow(_ n: Notification) {
        if let f = n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
            composerBottom.constant = -f.height
            UIView.animate(withDuration: 0.25) { self.view.layoutIfNeeded() }
            scrollToBottom()
        }
    }

    @objc private func kbWillHide(_ n: Notification) {
        composerBottom.constant = 0
        UIView.animate(withDuration: 0.25) { self.view.layoutIfNeeded() }
    }

    private func scrollToBottom() {
        guard !msgs.isEmpty else { return }
        DispatchQueue.main.async {
            let i = IndexPath(row: self.msgs.count - 1, section: 0)
            self.table.scrollToRow(at: i, at: .bottom, animated: true)
        }
    }

    // MARK: table

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { msgs.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: BubbleCell.id, for: indexPath) as! BubbleCell
        c.configure(msgs[indexPath.row])
        return c
    }

    // MARK: input

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        doSend()
        return true
    }
}
